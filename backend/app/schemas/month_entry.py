from datetime import date, datetime

from decimal import Decimal
from typing import Annotated

from pydantic import BaseModel, Field, model_validator

from app.models.month_entry import EntryMode, EntryStatus


BankCredit = Annotated[Decimal, Field(ge=0, max_digits=12, decimal_places=2)]


class MonthEntryBase(BaseModel):
    group_id: int
    entry_month: date
    entry_mode: EntryMode
    savings_collected: float = Field(default=0, ge=0)
    internal_loan_principal_disbursed: float = Field(default=0, ge=0)
    internal_loan_interest_collected: float = Field(default=0, ge=0)
    to_bank: float = Field(default=0, ge=0)
    from_bank: float = Field(default=0, ge=0)
    notes: str | None = None


class MonthEntryCreate(MonthEntryBase):
    bank_interest_received: BankCredit = Decimal(0)
    # SOFA amounts — backend links them to the active sofa_loan for the group
    sofa_disbursed: float = Field(default=0, ge=0)
    sofa_repayment: float = Field(default=0, ge=0)
    sofa_interest: float = Field(default=0, ge=0)


class MonthEntryUpdate(BaseModel):
    bank_interest_received: BankCredit | None = None
    expected_revision: int | None = Field(default=None, ge=0)
    savings_collected: float | None = Field(default=None, ge=0)
    internal_loan_principal_disbursed: float | None = Field(default=None, ge=0)
    internal_loan_interest_collected: float | None = Field(default=None, ge=0)
    to_bank: float | None = Field(default=None, ge=0)
    from_bank: float | None = Field(default=None, ge=0)
    sofa_disbursed: float | None = Field(default=None, ge=0)
    sofa_repayment: float | None = Field(default=None, ge=0)
    sofa_interest: float | None = Field(default=None, ge=0)
    notes: str | None = None
    status: EntryStatus | None = None

    @model_validator(mode="after")
    def reject_null_bank_credit(self):
        if "bank_interest_received" in self.model_fields_set and self.bank_interest_received is None:
            raise ValueError("Bank interest received cannot be null.")
        return self


class MonthEntryRead(MonthEntryBase):
    id: int
    revision: int
    bank_interest_received: float = 0
    status: EntryStatus
    warning_flags: list[str]
    source_count: int
    sofa_loan_entry_id: int | None = None
    # Denormalized from sofa_loan_entries JOIN — default 0 when no linked entry
    sofa_disbursed: float = 0.0
    sofa_repayment: float = 0.0
    sofa_interest: float = 0.0
    created_at: datetime
    updated_at: datetime

    # Historical data may contain negative values (ledger corrections) — remove ge=0
    savings_collected: float = 0
    internal_loan_principal_disbursed: float = 0
    internal_loan_interest_collected: float = 0
    to_bank: float = 0
    from_bank: float = 0

    model_config = {"from_attributes": True}
