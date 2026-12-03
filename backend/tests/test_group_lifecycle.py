from jose import jwt

from app.core.config import settings
from app.models.user import User, UserRole


def auth(user_id):
    token = jwt.encode(
        {"sub": user_id}, settings.jwt_secret_key, algorithm=settings.jwt_algorithm
    )
    return {"Authorization": f"Bearer {token}"}


def test_manage_group_and_preserve_history(client, db):
    db.add(User(user_id="admin", password_hash="x", name="Admin", role=UserRole.ADMIN))
    db.commit()
    admin = auth("admin")
    entry = {"group_id": 1, "entry_month": "2026-09-01", "entry_mode": "manual"}
    assert client.post("/api/v1/month-entries", json=entry).status_code == 200

    group = {"name": "Malar", "village_name": "Sittilingi", "code": "MALAR", "meeting_day": "6"}
    assert client.post("/api/v1/groups", json=group, headers=auth("field1")).status_code == 403
    assert client.post("/api/v1/groups", json=group, headers=admin).status_code == 201
    assert client.patch("/api/v1/groups/1", json={"is_active": False}, headers=auth("field1")).status_code == 403
    changed = client.patch(
        "/api/v1/groups/1", json={"name": "Iyarkai", "is_active": False}, headers=admin
    )
    assert changed.status_code == 200
    assert changed.json()["id"] == 1
    assert changed.json()["name"] == "Iyarkai"
    assert changed.json()["is_active"] is False
    assert "opening_bank_balance" not in changed.json()

    before = client.get("/api/v1/month-entries").json()
    later = {"group_id": 1, "entry_month": "2026-10-01", "entry_mode": "manual"}
    denied = client.post("/api/v1/month-entries", json=later)
    assert denied.status_code == 409
    assert denied.json()["detail"]["code"] == "group_inactive"
    assert client.get("/api/v1/month-entries").json() == before
    assert client.patch("/api/v1/groups/1", json={"is_active": True}, headers=admin).json()["is_active"]
    assert client.post("/api/v1/month-entries", json=later).status_code == 200
