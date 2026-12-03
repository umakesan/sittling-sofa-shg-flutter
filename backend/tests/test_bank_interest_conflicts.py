import pytest


def test_bank_credit_and_stale_edit(client):
    base = {
        "group_id": 1,
        "entry_month": "2026-09-01",
        "entry_mode": "manual",
        "to_bank": 32850,
        "from_bank": 2570,
    }
    created = client.post("/api/v1/month-entries", json=base)
    assert created.status_code == 200
    original = created.json()
    assert original["bank_interest_received"] == 0
    url = f"/api/v1/month-entries/{original['id']}"

    saved = client.patch(
        url, json={"expected_revision": original["revision"], "bank_interest_received": 420.25}
    ).json()
    assert saved["bank_interest_received"] == 420.25
    assert saved["revision"] == original["revision"] + 1
    assert saved["to_bank"] - saved["from_bank"] + saved["bank_interest_received"] == 30700.25

    stale = client.patch(
        url,
        json={
            "expected_revision": original["revision"],
            "bank_interest_received": 0,
            "savings_collected": 5000,
        },
    )
    assert stale.status_code == 409
    assert stale.json()["detail"]["entry"] == saved
    assert client.get(url).json() == saved

    old_client = client.patch(url, json={"savings_collected": 4800}).json()
    assert old_client["bank_interest_received"] == 420.25
    clear = client.patch(
        url, json={"expected_revision": old_client["revision"], "bank_interest_received": 0}
    ).json()
    assert clear["bank_interest_received"] == 0


@pytest.mark.parametrize("value", [None, -1, "420.123", "10000000000.00"])
def test_invalid_bank_credit(client, value):
    entry = client.post(
        "/api/v1/month-entries",
        json={"group_id": 1, "entry_month": "2026-09-01", "entry_mode": "manual"},
    ).json()
    url = f"/api/v1/month-entries/{entry['id']}"
    assert client.patch(url, json={"bank_interest_received": value}).status_code == 422
    assert client.get(url).json() == entry


def test_duplicate_create_returns_saved_entry(client):
    payload = {
        "group_id": 1,
        "entry_month": "2026-09-01",
        "entry_mode": "manual",
        "bank_interest_received": 420,
    }
    original = client.post("/api/v1/month-entries", json=payload).json()
    duplicate = client.post("/api/v1/month-entries", json=payload)
    assert duplicate.status_code == 409
    assert duplicate.json()["detail"]["entry"] == original
    assert client.get("/api/v1/month-entries").json() == [original]
