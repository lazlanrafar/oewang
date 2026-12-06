"""The system prompt.

A golden file rather than an assertion per line: the prompt is one artefact,
and a change to any part of it should arrive as a diff somebody reads
(docs/ai/service.md#testing). The cases below the golden test are the
branches the golden context cannot cover at the same time.
"""

from __future__ import annotations

from pathlib import Path

from app.modules.chat.prompt import build_system_prompt
from app.modules.chat.schemas import (
    AgentSettings,
    Attachment,
    Category,
    Wallet,
    WorkspaceContext,
)

GOLDEN = Path(__file__).parent / "golden" / "chat_system_prompt.txt"

CONTEXT = WorkspaceContext(
    currency_code="IDR",
    today="2026-11-02",
    timezone="Asia/Makassar",
    wallets=[
        Wallet(id="clxwallet1", name="Cash", balance="250000.0000", is_default=True),
        Wallet(id="clxwallet2", name="Savings USD", balance="1200.0000", currency_code="USD"),
    ],
    categories=[
        Category(id="clxcat1", name="Food", type="expense"),
        Category(id="clxcat2", name="Transport", type="expense"),
        Category(id="clxcat3", name="Salary", type="income"),
    ],
)


def test_the_prompt_for_a_fixed_context_matches_the_golden_file() -> None:
    prompt = build_system_prompt(
        role="admin",
        context=CONTEXT,
        settings=AgentSettings(
            custom_instructions="Always name the wallet.", response_language="auto"
        ),
    )

    assert prompt == GOLDEN.read_text()


def test_the_date_block_is_precomputed() -> None:
    """The model derives no boundary, so each one is in the prompt already
    (D27). A quarter is the case that goes wrong quietly."""
    prompt = build_system_prompt(
        role="admin",
        context=CONTEXT.model_copy(update={"today": CONTEXT.today.replace(month=2, day=14)}),
        settings=AgentSettings(),
    )

    assert "- Today: 2026-02-14 (Q1 2026)" in prompt
    assert "- This month: 2026-02-01 to 2026-02-14" in prompt
    assert "- This quarter: 2026-01-01 to 2026-02-14" in prompt
    assert "- This year: 2026-01-01 to 2026-02-14" in prompt


# CHAT-15
def test_the_prompt_forbids_arithmetic() -> None:
    """D27 is the rule the whole product leans on: a model's arithmetic
    error looks exactly like a correct answer."""
    prompt = build_system_prompt(role="owner", context=CONTEXT, settings=AgentSettings())

    assert "You do no arithmetic." in prompt
    assert "Never invent or guess a number" in prompt


def test_a_member_is_told_writes_will_be_refused() -> None:
    """Guidance, not the control: the API refuses the write whatever the
    prompt said (SEC-23)."""
    prompt = build_system_prompt(role="member", context=CONTEXT, settings=AgentSettings())

    assert "every write will be refused" in prompt
    assert "Reads and writes are both allowed" not in prompt


def test_the_language_rule_follows_the_setting() -> None:
    for language, expected in (
        ("auto", "Reply in the language the user wrote in."),
        ("english", "Reply in English"),
        ("indonesian", "Reply in Bahasa Indonesia"),
    ):
        prompt = build_system_prompt(
            role="admin",
            context=CONTEXT,
            settings=AgentSettings(response_language=language),
        )
        assert expected in prompt


def test_custom_instructions_are_absent_when_there_are_none() -> None:
    """An empty section would read as an instruction to the model."""
    for value in (None, "", "   "):
        prompt = build_system_prompt(
            role="admin",
            context=CONTEXT,
            settings=AgentSettings(custom_instructions=value),
        )
        assert "## Custom instructions" not in prompt


def test_balances_are_quoted_not_computed() -> None:
    """A wallet with its own currency keeps it (D37), and the string on the
    wire is the string in the prompt (D12)."""
    prompt = build_system_prompt(role="admin", context=CONTEXT, settings=AgentSettings())

    assert "- Cash (IDR 250000.0000, default) [id: clxwallet1]" in prompt
    assert "- Savings USD (USD 1200.0000) [id: clxwallet2]" in prompt


def test_an_empty_workspace_says_so() -> None:
    empty = WorkspaceContext(currency_code="IDR", today="2026-11-02")

    prompt = build_system_prompt(role="admin", context=empty, settings=AgentSettings())

    assert "This workspace has no wallets yet." in prompt
    assert "This workspace has no categories yet." in prompt
    # No timezone was given, so the line is dropped rather than guessed.
    assert "- Timezone:" not in prompt


def test_the_web_prompt_is_unchanged_by_the_channel_default() -> None:
    """The golden file is the web prompt; naming the channel changes nothing."""
    assert build_system_prompt(
        role="owner", context=CONTEXT, settings=AgentSettings()
    ) == build_system_prompt(role="owner", context=CONTEXT, settings=AgentSettings(), channel="web")


# TG-8
def test_a_telegram_turn_is_asked_for_plain_text_without_links() -> None:
    """A Telegram reply is sent with no parse mode, so Markdown would arrive
    as literal asterisks and an entity link is a route that only exists in
    the web app (D86)."""
    prompt = build_system_prompt(
        role="owner", context=CONTEXT, settings=AgentSettings(), channel="telegram"
    )

    assert "Write plain text for a phone chat" in prompt
    assert "Markdown table" not in prompt
    assert "## Entity links" not in prompt
    assert "## Saved card" not in prompt
    assert "#txn:" not in prompt
    # Everything that is a control stays.
    assert "You do no arithmetic" in prompt
    assert "A destructive tool needs a separate confirming turn" in prompt


# OEW-135
def test_a_turn_with_files_is_told_the_receipt_panel_reads_them() -> None:
    """The model never sees a file (D24). Told nothing, it answers that no
    file arrived while the panel beside it is reading the receipt."""
    receipt = Attachment(
        vault_file_id="clxfile1", type="image/jpeg", url="/v1/vault/files/clxfile1/chunks/0"
    )
    prompt = build_system_prompt(
        role="owner", context=CONTEXT, settings=AgentSettings(), attachments=[receipt]
    )

    assert "## Attached files" in prompt
    assert "- image/jpeg" in prompt
    assert "Never ask the user to" in prompt
    # The file is named by type, never fetched: its id and address stay out.
    assert "clxfile1" not in prompt
    # A turn without files, and a Telegram turn, carry no such section.
    assert "## Attached files" not in build_system_prompt(
        role="owner", context=CONTEXT, settings=AgentSettings()
    )
    assert "## Attached files" not in build_system_prompt(
        role="owner",
        context=CONTEXT,
        settings=AgentSettings(),
        channel="telegram",
        attachments=[receipt],
    )


# OEW-143
def test_prompt_instructs_parallel_multi_transaction_batching_and_idr_shorthand() -> None:
    prompt = build_system_prompt(role="admin", context=CONTEXT, settings=AgentSettings())

    assert "call\n   create_transaction in parallel in a single round" in prompt
    assert 'small bare numbers under 1000 (e.g. "40k", "56", "5")' in prompt
    assert "ask with present_choices before saving any" in prompt
