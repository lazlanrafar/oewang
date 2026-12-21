/**
 * The card a transaction saved from the web chat is answered with (OEW-135).
 *
 * The API builds it from the database and sends it as an `artifact` event of
 * type `transaction`, the same way it sends an analysis (D88); it is stored
 * on the tool call and re-read by id each time the conversation loads. So
 * the shape is the API's own, every figure already formatted (D27) and no
 * amount ever a number (D12). It is drawn inline under the reply rather than
 * in the canvas.
 */

export const CARD_KIND = 'transaction';

export type TransactionCard = {
	transaction_id: string;
	type: 'expense' | 'income' | 'transfer';
	name: string | null;
	amount_formatted: string;
	category_id: string | null;
	category_name: string | null;
	wallet_id: string;
	wallet_name: string;
	to_wallet_name: string | null;
	/** YYYY-MM-DD. */
	date: string;
	items: TransactionCardItem[];
	/** This month's expense total when the row was saved. */
	month_total_formatted?: string | null;
	/** The row's category and its own month total then, frozen together (OEW-137). */
	month_category_name?: string | null;
	month_category_total_formatted?: string | null;
	/** The vault files attached to the row now: how the chat knows a receipt was confirmed. */
	attachment_ids: string[];
	deleted: boolean;
};

/**
 * One line of the transaction, with its own category (TXN-24). The raw
 * fields are there because a category change replaces the item whole, so
 * the rest is sent back as it was read (TXN-27). Money stays a string (D12).
 */
export type TransactionCardItem = {
	id: string;
	name: string;
	brand: string | null;
	quantity: string | null;
	unit: string | null;
	unit_price: string | null;
	amount: string;
	amount_formatted: string;
	category_id: string | null;
	category_name: string | null;
	notes: string | null;
};

/** A card from loose JSON: the stream frame or the stored attachment. */
export function readTransactionCard(type: unknown, payload: unknown): TransactionCard | null {
	if (type !== CARD_KIND) return null;
	if (typeof payload !== 'object' || payload === null || Array.isArray(payload)) return null;

	const card = payload as Partial<TransactionCard>;
	if (typeof card.transaction_id !== 'string' || card.transaction_id === '') return null;

	return {
		...card,
		items: Array.isArray(card.items) ? card.items : [],
		attachment_ids: Array.isArray(card.attachment_ids) ? card.attachment_ids : []
	} as TransactionCard;
}

/**
 * The one month total a reply closes on, with the last row's category total
 * when it has one, as the Telegram reply does.
 *
 * The last card's: it was worked out after every write before it in the
 * same turn, so it is the newest figure the reply has.
 */
export function closingTotal(
	cards: TransactionCard[]
): { total: string; category: string | null; categoryTotal: string | null } | null {
	const card = cards.at(-1);
	if (!card?.month_total_formatted) return null;
	const category = card.month_category_name ?? null;
	const categoryTotal = category ? (card.month_category_total_formatted ?? null) : null;
	return {
		total: card.month_total_formatted,
		category: categoryTotal ? category : null,
		categoryTotal
	};
}

/**
 * The saved card that confirmed a receipt: the newest live one whose row
 * has that file attached. A deleted row confirms nothing, so its receipt
 * can be confirmed again.
 */
export function receiptCard(cards: TransactionCard[], fileId: string): TransactionCard | null {
	return cards.findLast((card) => !card.deleted && card.attachment_ids.includes(fileId)) ?? null;
}
