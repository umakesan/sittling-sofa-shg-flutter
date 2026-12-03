from datetime import datetime

from pydantic import BaseModel, StringConstraints, model_validator
from typing import Annotated


class GroupBase(BaseModel):
    name: str
    village_name: str
    code: str
    register_template: str = "default_v1"
    is_active: bool = True
    meeting_day: str | None = None


class GroupCreate(GroupBase):
    pass


class GroupUpdate(BaseModel):
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)] | None = None
    village_name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1)] | None = None
    code: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=50)] | None = None
    is_active: bool | None = None
    meeting_day: Annotated[str, StringConstraints(pattern=r"^(?:[1-9]|[12][0-9]|3[01])$")] | None = None

    @model_validator(mode="after")
    def validate_supplied_fields(self):
        for field in self.model_fields_set - {"meeting_day"}:
            if getattr(self, field) is None:
                raise ValueError(f"{field} cannot be null")
        return self


class GroupRead(GroupBase):
    id: int
    village_id: int
    created_at: datetime
    updated_at: datetime

    model_config = {"from_attributes": True}
