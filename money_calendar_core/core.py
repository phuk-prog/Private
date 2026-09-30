from __future__ import annotations
from dataclasses import dataclass, asdict
from hashlib import sha256
from typing import Literal
import json
import time

Status = Literal["candidate", "verified", "active", "retired"]

@dataclass(frozen=True)
class Evidence:
    source: str
    kind: str
    subject: str
    payload_hash: str
    observed_at: int

    @staticmethod
    def from_payload(source: str, kind: str, subject: str, payload: str) -> "Evidence":
        return Evidence(source, kind, subject, sha256(payload.encode()).hexdigest(), int(time.time()))

@dataclass
class Lesson:
    lesson_id: str
    trigger: str
    root_cause: str
    prevention: str
    evidence_hashes: list[str]
    status: Status = "candidate"

    def promote(self, independently_verified: bool) -> None:
        if not independently_verified:
            raise ValueError("Independent verification required")
        if not self.evidence_hashes:
            raise ValueError("Evidence required")
        self.status = "active"

    def retire(self) -> None:
        self.status = "retired"

def lesson_id(trigger: str, root_cause: str, prevention: str) -> str:
    canonical = json.dumps([trigger, root_cause, prevention], separators=(",", ":"))
    return "MCL-" + sha256(canonical.encode()).hexdigest()[:12]

def candidate_lesson(trigger: str, root_cause: str, prevention: str, evidence: list[Evidence]) -> Lesson:
    return Lesson(
        lesson_id(trigger, root_cause, prevention),
        trigger,
        root_cause,
        prevention,
        sorted({item.payload_hash for item in evidence}),
    )

def serialize_lesson(lesson: Lesson) -> str:
    return json.dumps(asdict(lesson), sort_keys=True, separators=(",", ":"))
