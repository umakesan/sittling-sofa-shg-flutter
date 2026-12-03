from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, contains_eager

from app.api.deps import db_session, require_admin
from app.models.group import Group
from app.models.village import Village
from app.schemas.group import GroupCreate, GroupRead, GroupUpdate

router = APIRouter()


def _to_read(g: Group) -> GroupRead:
    return GroupRead(
        id=g.id,
        name=g.name,
        village_name=g.village.name,
        village_id=g.village_id,
        code=g.code,
        register_template=g.register_template,
        is_active=g.is_active,
        meeting_day=g.meeting_day,
        created_at=g.created_at,
        updated_at=g.updated_at,
    )


@router.get("", response_model=list[GroupRead])
def list_groups(db: Session = Depends(db_session)) -> list[GroupRead]:
    groups = (
        db.query(Group)
        .join(Group.village)
        .options(contains_eager(Group.village))
        .order_by(Village.name, Group.name)
        .all()
    )
    return [_to_read(g) for g in groups]


@router.post("", response_model=GroupRead, status_code=status.HTTP_201_CREATED)
def create_group(
    payload: GroupCreate,
    db: Session = Depends(db_session),
    _: None = Depends(require_admin),
) -> GroupRead:
    if db.query(Group).filter(Group.code == payload.code).first():
        raise HTTPException(status_code=409, detail="Group code already exists")

    village = db.query(Village).filter(Village.name == payload.village_name).first()
    if not village:
        raise HTTPException(
            status_code=422,
            detail=f"Village '{payload.village_name}' not found. Create it first.",
        )

    data = payload.model_dump(exclude={"village_name"})
    group = Group(**data, village_id=village.id)
    db.add(group)
    db.commit()
    db.refresh(group)
    group.village = village
    return _to_read(group)


@router.patch("/{group_id}", response_model=GroupRead)
def update_group(
    group_id: int,
    payload: GroupUpdate,
    db: Session = Depends(db_session),
    _: None = Depends(require_admin),
) -> GroupRead:
    group = db.get(Group, group_id, with_for_update=True)
    if group is None:
        raise HTTPException(status_code=404, detail="Group not found.")
    fields = payload.model_dump(exclude_unset=True)
    village_name = fields.pop("village_name", None)
    if village_name is not None:
        village = db.query(Village).filter(Village.name == village_name).first()
        if village is None:
            raise HTTPException(status_code=422, detail="Village not found.")
        group.village = village
    for field, value in fields.items():
        setattr(group, field, value)
    try:
        db.commit()
    except IntegrityError as error:
        db.rollback()
        constraint = getattr(getattr(error.orig, "diag", None), "constraint_name", None)
        duplicate_code = (
            constraint == "groups_code_key"
            or "UNIQUE constraint failed: groups.code" in str(error.orig)
        )
        detail = "Group code already exists." if duplicate_code else "Group changes conflict with existing data."
        raise HTTPException(status_code=409, detail=detail) from error
    return _to_read(group)
