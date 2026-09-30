import unittest
from core import Evidence, candidate_lesson

class CoreLearningTests(unittest.TestCase):
    def test_candidate_deduplicates_evidence(self):
        e = Evidence("github", "ci_failure", "sha", "hash", 1)
        lesson = candidate_lesson("format failure", "whole file not formatted", "format whole changed file", [e, e])
        self.assertEqual(lesson.status, "candidate")
        self.assertEqual(lesson.evidence_hashes, ["hash"])

    def test_cannot_promote_without_independent_verification(self):
        e = Evidence("github", "ci_failure", "sha", "hash", 1)
        lesson = candidate_lesson("failure", "cause", "prevention", [e])
        with self.assertRaises(ValueError):
            lesson.promote(False)

    def test_verified_lesson_can_activate_and_retire(self):
        e = Evidence("github", "ci_failure", "sha", "hash", 1)
        lesson = candidate_lesson("failure", "cause", "prevention", [e])
        lesson.promote(True)
        self.assertEqual(lesson.status, "active")
        lesson.retire()
        self.assertEqual(lesson.status, "retired")

if __name__ == "__main__":
    unittest.main()
