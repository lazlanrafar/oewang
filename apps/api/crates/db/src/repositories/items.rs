//! Line items across every transaction: what was bought, when, and at
//! what price (ITM-1, ITM-2).
//!
//! An item is identified by its name, trimmed and lowercased, together with
//! the currency of the wallet that paid for it. "Beras 5kg" and "beras 5kg "
//! are one item; the same name bought in IDR and in SGD is two, because a
//! lowest and a highest price across two currencies would compare numbers
//! that do not mean the same thing.
//!
//! The price of one purchase is the unit price when the item has one, else
//! the amount divided by the quantity, else the amount. Worked out here, in
//! `numeric`, so no float touches it (D12).
//!
//! A line with a negative amount is a discount, not a thing bought, so it
//! is never an item. It is reported instead on every purchase from the same
//! transaction, as `transaction_discount`: the receipt does not say which
//! item a discount belongs to in a form that survives storage (items keep
//! no position), so it is stated for the receipt rather than guessed for an
//! item (D97).
//!
//! The wallet is joined for its currency only, and deliberately without
//! `deleted_at`: archiving a wallet does not unbuy what it paid for, and
//! the transaction itself is still filtered as live.

use chrono::{DateTime, Utc};
use rust_decimal::Decimal;
use sqlx::{PgExecutor, QueryBuilder};

/// One purchase's price, as described above.
const PRICE: &str = "COALESCE(i.unit_price, \
     CASE WHEN i.quantity > 0 THEN round(i.amount / i.quantity, 4) END, \
     i.amount)";

/// The identity of an item.
const KEY: &str = "lower(btrim(i.name))";

/// The sum of the discount lines on the purchase's transaction, or null
/// when it had none.
const DISCOUNT: &str = "(SELECT sum(d.amount) FROM transaction_items d \
     WHERE d.transaction_id = i.transaction_id AND d.workspace_id = i.workspace_id \
       AND d.deleted_at IS NULL AND d.amount < 0)";

/// Which purchases to include in the items database (OEW-144).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum ItemSource {
    /// Both `transaction_items` rows and standalone expense transactions.
    #[default]
    All,
    /// Only rows from `transaction_items` (receipts and itemized entries).
    Items,
    /// Only standalone expense transactions that carry no live line items.
    Transactions,
}

/// Which items, before paging.
#[derive(Debug, Default)]
pub struct ItemFilters<'a> {
    /// Matches anywhere in the name, case-insensitively.
    pub search: Option<&'a str>,
    /// One exact item, by its key. The handler requires `currency` with it,
    /// because an item is a key in one currency.
    pub key: Option<&'a str>,
    /// Items paid for in this currency.
    pub currency: Option<&'a str>,
    /// Whether to include line items, standalone expenses, or both.
    pub source: ItemSource,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ItemSortField {
    LastBought,
    Name,
    Purchases,
    LastPrice,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ItemSort {
    pub field: ItemSortField,
    pub descending: bool,
}

impl ItemSort {
    /// Fixed SQL per field, never interpolated from input. The key and the
    /// currency break ties, so a page boundary is stable.
    fn order_by(self) -> &'static str {
        use ItemSortField::*;
        match (self.field, self.descending) {
            (LastBought, true) => " ORDER BY last_bought_at DESC, key, currency_code",
            (LastBought, false) => " ORDER BY last_bought_at ASC, key, currency_code",
            (Name, true) => " ORDER BY key DESC, currency_code",
            (Name, false) => " ORDER BY key ASC, currency_code",
            (Purchases, true) => " ORDER BY purchases DESC, key, currency_code",
            (Purchases, false) => " ORDER BY purchases ASC, key, currency_code",
            (LastPrice, true) => " ORDER BY last_price DESC, key, currency_code",
            (LastPrice, false) => " ORDER BY last_price ASC, key, currency_code",
        }
    }
}

/// One item, summed over every time it was bought.
#[derive(Debug, Clone, sqlx::FromRow)]
pub struct ItemSummaryRow {
    pub key: String,
    /// As it was written on the most recent purchase.
    pub name: String,
    pub currency_code: String,
    pub purchases: i64,
    pub last_bought_at: DateTime<Utc>,
    pub last_price: Decimal,
    pub last_quantity: Option<Decimal>,
    pub last_unit: Option<String>,
    pub last_transaction_id: String,
    /// The discount lines on the latest purchase's receipt, summed; negative.
    pub last_discount: Option<Decimal>,
    pub min_price: Decimal,
    pub max_price: Decimal,
}

/// One time an item was bought.
#[derive(Debug, Clone, sqlx::FromRow)]
pub struct ItemPurchaseRow {
    pub id: String,
    pub transaction_id: String,
    pub transaction_name: Option<String>,
    pub wallet_name: String,
    pub date: DateTime<Utc>,
    pub name: String,
    pub brand: Option<String>,
    pub quantity: Option<Decimal>,
    pub unit: Option<String>,
    pub price: Decimal,
    pub amount: Decimal,
    pub currency_code: String,
    /// The discount lines on this purchase's receipt, summed; negative.
    pub transaction_discount: Option<Decimal>,
    /// `"item"` when from `transaction_items`, `"transaction"` when from a
    /// standalone itemless expense (OEW-144).
    pub source: String,
}

/// Append the CTE body `entries` holding every matching purchase row across
/// line items and/or standalone expense transactions (OEW-144).
fn push_entries<'a>(
    builder: &mut QueryBuilder<sqlx::Postgres>,
    workspace_id: &'a str,
    filters: &ItemFilters<'a>,
) {
    let include_items = matches!(filters.source, ItemSource::All | ItemSource::Items);
    let include_transactions = matches!(filters.source, ItemSource::All | ItemSource::Transactions);

    if include_items {
        builder.push(format!(
            "SELECT i.id, {KEY} AS key, i.name, t.id AS transaction_id,
                    t.name AS transaction_name, w.name AS wallet_name, w.currency_code,
                    t.date, i.created_at, i.brand, i.quantity, i.unit,
                    {PRICE} AS price, i.amount, {DISCOUNT} AS discount,
                    'item'::text AS source
             FROM transaction_items i
             JOIN transactions t
               ON t.id = i.transaction_id AND t.workspace_id = i.workspace_id
             JOIN wallets w
               ON w.id = t.wallet_id AND w.workspace_id = t.workspace_id
             WHERE i.workspace_id = "
        ));
        builder.push_bind(workspace_id);
        builder.push(" AND i.deleted_at IS NULL AND t.deleted_at IS NULL AND i.amount >= 0");

        if let Some(search) = filters.search {
            builder.push(format_args!(" AND {KEY} ILIKE "));
            builder.push_bind(super::contains_pattern(search));
        }
        if let Some(key) = filters.key {
            builder.push(format_args!(" AND {KEY} = "));
            builder.push_bind(key);
        }
        if let Some(currency) = filters.currency {
            builder.push(" AND w.currency_code = ");
            builder.push_bind(currency);
        }
    }

    if include_items && include_transactions {
        builder.push(" UNION ALL ");
    }

    if include_transactions {
        builder.push(
            "SELECT t.id, lower(btrim(t.name)) AS key, t.name, t.id AS transaction_id,
                    t.name AS transaction_name, w.name AS wallet_name, w.currency_code,
                    t.date, t.created_at, NULL::text AS brand,
                    NULL::numeric AS quantity, NULL::text AS unit,
                    t.amount AS price, t.amount, NULL::numeric AS discount,
                    'transaction'::text AS source
             FROM transactions t
             JOIN wallets w
               ON w.id = t.wallet_id AND w.workspace_id = t.workspace_id
             WHERE t.workspace_id = ",
        );
        builder.push_bind(workspace_id);
        builder.push(
            " AND t.deleted_at IS NULL AND t.type = 'expense' AND t.amount >= 0
              AND t.name IS NOT NULL AND btrim(t.name) <> ''
              AND NOT EXISTS (
                  SELECT 1 FROM transaction_items ti
                  WHERE ti.transaction_id = t.id AND ti.workspace_id = t.workspace_id
                    AND ti.deleted_at IS NULL
              )
              AND NOT EXISTS (
                  SELECT 1 FROM debt_payments dp
                  WHERE dp.transaction_id = t.id AND dp.workspace_id = t.workspace_id
                    AND dp.deleted_at IS NULL
              )",
        );

        if let Some(search) = filters.search {
            builder.push(" AND lower(btrim(t.name)) ILIKE ");
            builder.push_bind(super::contains_pattern(search));
        }
        if let Some(key) = filters.key {
            builder.push(" AND lower(btrim(t.name)) = ");
            builder.push_bind(key);
        }
        if let Some(currency) = filters.currency {
            builder.push(" AND w.currency_code = ");
            builder.push_bind(currency);
        }
    }
}

/// One page of items, each summed over its purchases.
pub async fn list_items(
    executor: impl PgExecutor<'_>,
    workspace_id: &str,
    filters: &ItemFilters<'_>,
    sort: ItemSort,
    limit: i64,
    offset: i64,
) -> Result<Vec<ItemSummaryRow>, sqlx::Error> {
    let mut builder = QueryBuilder::new("WITH entries AS (");
    push_entries(&mut builder, workspace_id, filters);
    builder.push(
        "), purchases AS (
             SELECT key, name, currency_code, date, transaction_id, quantity, unit,
                    price, discount,
                    row_number() OVER (
                        PARTITION BY key, currency_code
                        ORDER BY date DESC, created_at DESC, id DESC
                    ) AS recency
             FROM entries
         ), items AS (
             SELECT key, currency_code,
                    max(name) FILTER (WHERE recency = 1) AS name,
                    count(*) AS purchases,
                    max(date) AS last_bought_at,
                    max(price) FILTER (WHERE recency = 1) AS last_price,
                    max(quantity) FILTER (WHERE recency = 1) AS last_quantity,
                    max(unit) FILTER (WHERE recency = 1) AS last_unit,
                    max(transaction_id) FILTER (WHERE recency = 1) AS last_transaction_id,
                    max(discount) FILTER (WHERE recency = 1) AS last_discount,
                    min(price) AS min_price,
                    max(price) AS max_price
             FROM purchases
             GROUP BY key, currency_code
         )
         SELECT * FROM items",
    );
    builder.push(sort.order_by());
    builder.push(" LIMIT ");
    builder.push_bind(limit);
    builder.push(" OFFSET ");
    builder.push_bind(offset);

    builder.build_query_as().fetch_all(executor).await
}

pub async fn count_items(
    executor: impl PgExecutor<'_>,
    workspace_id: &str,
    filters: &ItemFilters<'_>,
) -> Result<i64, sqlx::Error> {
    let mut builder = QueryBuilder::new("WITH entries AS (");
    push_entries(&mut builder, workspace_id, filters);
    builder
        .push(") SELECT count(*) FROM (SELECT 1 FROM entries GROUP BY key, currency_code) items");

    builder.build_query_scalar().fetch_one(executor).await
}

/// One page of the purchases of one item, newest first.
pub async fn list_purchases(
    executor: impl PgExecutor<'_>,
    workspace_id: &str,
    key: &str,
    currency_code: &str,
    source: ItemSource,
    limit: i64,
    offset: i64,
) -> Result<Vec<ItemPurchaseRow>, sqlx::Error> {
    let filters = ItemFilters {
        search: None,
        key: Some(key),
        currency: Some(currency_code),
        source,
    };
    let mut builder = QueryBuilder::new("WITH entries AS (");
    push_entries(&mut builder, workspace_id, &filters);
    builder.push(
        ") SELECT id, transaction_id, transaction_name, wallet_name, date, name, brand,
                  quantity, unit, price, amount, currency_code,
                  discount AS transaction_discount, source
           FROM entries
           ORDER BY date DESC, created_at DESC, id DESC
           LIMIT ",
    );
    builder.push_bind(limit);
    builder.push(" OFFSET ");
    builder.push_bind(offset);

    builder.build_query_as().fetch_all(executor).await
}

pub async fn count_purchases(
    executor: impl PgExecutor<'_>,
    workspace_id: &str,
    key: &str,
    currency_code: &str,
    source: ItemSource,
) -> Result<i64, sqlx::Error> {
    let filters = ItemFilters {
        search: None,
        key: Some(key),
        currency: Some(currency_code),
        source,
    };
    let mut builder = QueryBuilder::new("WITH entries AS (");
    push_entries(&mut builder, workspace_id, &filters);
    builder.push(") SELECT count(*) FROM entries");

    builder.build_query_scalar().fetch_one(executor).await
}

/// The category last given to an item of each name, in the order asked
/// (TXN-29).
///
/// "The same item" is the key above, compared in SQL so the trimming and
/// the lowercasing are the ones the item list uses. The newest purchase
/// that has a category wins, so a correction made on the latest receipt is
/// what the next one starts from. A category that was deleted since is not
/// an answer. Nothing is stored for this: the past items are the rules.
pub async fn last_categories(
    executor: impl PgExecutor<'_>,
    workspace_id: &str,
    names: &[&str],
) -> Result<Vec<Option<String>>, sqlx::Error> {
    let mut builder = QueryBuilder::new("SELECT n.ord, h.category_id FROM unnest(");
    builder.push_bind(names);
    builder.push(
        "::text[]) WITH ORDINALITY AS n(name, ord)
         CROSS JOIN LATERAL (
             SELECT i.category_id
             FROM transaction_items i
             JOIN transactions t
               ON t.id = i.transaction_id AND t.workspace_id = i.workspace_id
             JOIN categories c
               ON c.id = i.category_id AND c.workspace_id = i.workspace_id
             WHERE i.workspace_id = ",
    );
    builder.push_bind(workspace_id);
    builder.push(format_args!(
        " AND i.deleted_at IS NULL AND t.deleted_at IS NULL AND c.deleted_at IS NULL
               AND i.amount >= 0 AND {KEY} = lower(btrim(n.name))
             ORDER BY t.date DESC, i.updated_at DESC, i.id DESC
             LIMIT 1
         ) h"
    ));
    let rows: Vec<(i64, String)> = builder.build_query_as().fetch_all(executor).await?;

    let mut out = vec![None; names.len()];
    for (ord, category_id) in rows {
        if let Some(slot) = out.get_mut(ord as usize - 1) {
            *slot = Some(category_id);
        }
    }
    Ok(out)
}
