from datetime import date

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.deps import db_session
from app.models.group import Group
from app.models.month_entry import MonthEntry
from app.models.sofa_loan import SofaLoan
from app.models.sofa_loan_entry import SofaLoanEntry
from app.schemas.month_entry import MonthEntryCreate, MonthEntryRead, MonthEntryUpdate
from app.services.validation import build_warning_flags, derive_status

from app.services.groups import require_active_group

router = APIRouter()


def _to_read(entry: MonthEntry, sle: SofaLoanEntry | None) -> MonthEntryRead:
    return MonthEntryRead(
        id=entry.id,
        group_id=entry.group_id,
        entry_month=entry.entry_month,
        entry_mode=entry.entry_mode,
        status=entry.status,
        savings_collected=float(entry.savings_collected),
        internal_loan_principal_disbursed=float(entry.internal_loan_principal_disbursed),
        internal_loan_interest_collected=float(entry.internal_loan_interest_collected),
        to_bank=float(entry.to_bank),
        from_bank=float(entry.from_bank),
        bank_interest_received=float(entry.bank_interest_received),
        revision=entry.revision,
        notes=entry.notes,
        warning_flags=entry.warning_flags or [],
        source_count=entry.source_count,
        sofa_loan_entry_id=entry.sofa_loan_entry_id,
        sofa_disbursed=float(sle.disbursed) if sle else 0.0,
        sofa_repayment=float(sle.repayment) if sle else 0.0,
        sofa_interest=float(sle.interest_collected) if sle else 0.0,
        created_at=entry.created_at,
        updated_at=entry.updated_at,
    )


def _upsert_sofa(
    db: Session,
    group_id: int,
    entry_month: date,
    disbursed: float,
    repayment: float,
    interest: float,
) -> SofaLoanEntry:
    active_loan = (
        db.query(SofaLoan)
        .filter(SofaLoan.group_id == group_id, SofaLoan.status == "active")
        .first()
    )
    if not active_loan:
        raise HTTPException(
            status_code=422,
            detail="No active SOFA loan for this group. Create one first.",
        )

    sle = (
        db.query(SofaLoanEntry)
        .filter(
            SofaLoanEntry.sofa_loan_id == active_loan.id,
            SofaLoanEntry.entry_month == entry_month,
        )
        .first()
    )
    if sle:
        sle.disbursed = disbursed
        sle.repayment = repayment
        sle.interest_collected = interest
    else:
        sle = SofaLoanEntry(
            sofa_loan_id=active_loan.id,
            entry_month=entry_month,
            disbursed=disbursed,
            repayment=repayment,
            interest_collected=interest,
        )
        db.add(sle)
        db.flush()

    return sle


@router.get("", response_model=list[MonthEntryRead])
def list_month_entries(db: Session = Depends(db_session)) -> list[MonthEntryRead]:
    pairs = (
        db.query(MonthEntry, SofaLoanEntry)
        .outerjoin(SofaLoanEntry, MonthEntry.sofa_loan_entry_id == SofaLoanEntry.id)
        .order_by(MonthEntry.entry_month.desc())
        .all()
    )
    return [_to_read(entry, sle) for entry, sle in pairs]


def _linked_loan_entry(db: Session, entry: MonthEntry) -> SofaLoanEntry | None:
    if entry.sofa_loan_entry_id is None:
        return None
    return db.get(SofaLoanEntry, entry.sofa_loan_entry_id)


def _entry_conflict(db: Session, entry: MonthEntry) -> HTTPException:
    saved = _to_read(entry, _linked_loan_entry(db, entry))
    return HTTPException(
        status_code=409,
        detail={"code": "entry_conflict", "entry": saved.model_dump(mode="json")},
    )


@router.post("", response_model=MonthEntryRead)
def create_month_entry(
    payload: MonthEntryCreate, db: Session = Depends(db_session)
) -> MonthEntryRead:
    # Serialize new monthly work with group status changes. Check for a saved
    # entry first so a committed retry can reconcile even after deactivation.
    db.get(Group, payload.group_id, with_for_update=True)
    existing = db.query(MonthEntry).filter_by(
        group_id=payload.group_id, entry_month=payload.entry_month,
    ).first()
    if existing is not None:
        raise _entry_conflict(db, existing)
    require_active_group(db, payload.group_id)
    sofa_disbursed = payload.sofa_disbursed
    sofa_repayment = payload.sofa_repayment
    sofa_interest = payload.sofa_interest

    entry_data = payload.model_dump(
        exclude={"sofa_disbursed", "sofa_repayment", "sofa_interest"}
    )
    entry = MonthEntry(**entry_data)

    sle = None
    if sofa_disbursed or sofa_repayment or sofa_interest:
        sle = _upsert_sofa(
            db, payload.group_id, payload.entry_month,
            sofa_disbursed, sofa_repayment, sofa_interest,
        )
        entry.sofa_loan_entry_id = sle.id

    entry.warning_flags = build_warning_flags(entry)
    entry.status = derive_status(entry.warning_flags)
    db.add(entry)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        existing = db.query(MonthEntry).filter_by(
            group_id=payload.group_id, entry_month=payload.entry_month,
        ).first()
        if existing is None:
            raise
        raise _entry_conflict(db, existing)
    db.refresh(entry)
    if sle:
        db.refresh(sle)
    return _to_read(entry, sle)


@router.get("/{entry_id}", response_model=MonthEntryRead)
def get_month_entry(entry_id: int, db: Session = Depends(db_session)) -> MonthEntryRead:
    entry = db.get(MonthEntry, entry_id)
    if entry is None:
        raise HTTPException(status_code=404, detail="Month entry not found")
    sle = db.get(SofaLoanEntry, entry.sofa_loan_entry_id) if entry.sofa_loan_entry_id else None
    return _to_read(entry, sle)


@router.patch("/{entry_id}", response_model=MonthEntryRead)
def update_month_entry(
    entry_id: int,
    payload: MonthEntryUpdate,
    db: Session = Depends(db_session),
) -> MonthEntryRead:
    entry = db.get(MonthEntry, entry_id, with_for_update=True)
    if entry is None:
        raise HTTPException(status_code=404, detail="Month entry not found")

    fields = payload.model_dump(exclude_unset=True, exclude={"expected_revision"})
    if payload.expected_revision is not None and payload.expected_revision != entry.revision:
        raise _entry_conflict(db, entry)
    sofa_disbursed = fields.pop("sofa_disbursed", None)
    sofa_repayment = fields.pop("sofa_repayment", None)
    sofa_interest = fields.pop("sofa_interest", None)

    for key, value in fields.items():
        setattr(entry, key, value)

    sle = _linked_loan_entry(db, entry)
    if any(value is not None for value in (sofa_disbursed, sofa_repayment, sofa_interest)):
        if sle is not None:
            if sofa_disbursed is not None:
                sle.disbursed = sofa_disbursed
            if sofa_repayment is not None:
                sle.repayment = sofa_repayment
            if sofa_interest is not None:
                sle.interest_collected = sofa_interest
        elif sofa_disbursed or sofa_repayment or sofa_interest:
            require_active_group(db, entry.group_id)
            sle = _upsert_sofa(
                db, entry.group_id, entry.entry_month,
                sofa_disbursed or 0, sofa_repayment or 0, sofa_interest or 0,
            )
            entry.sofa_loan_entry_id = sle.id

    entry.revision += 1
    entry.warning_flags = build_warning_flags(entry)
    entry.status = derive_status(entry.warning_flags)
    db.add(entry)
    db.commit()
    db.refresh(entry)
    return _to_read(entry, sle)
