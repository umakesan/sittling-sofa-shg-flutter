from fastapi import HTTPException
from sqlalchemy.orm import Session

from app.models.group import Group


def require_active_group(db: Session, group_id: int) -> Group:
    group = db.get(Group, group_id, with_for_update=True)
    if group is None:
        raise HTTPException(status_code=404, detail="Group not found.")
    if not group.is_active:
        raise HTTPException(
            status_code=409,
            detail={
                "code": "group_inactive",
                "group_name": group.name,
                "message": "Ask an admin to restore the group, then retry.",
            },
        )
    return group
