"""Regression cases for incomplete and inconsistent native results."""
import unittest
from report import counts, validate, sandbox


class Reports(unittest.TestCase):
    def test_hspec(self):
        self.assertEqual(counts("chat", "432 examples, 0 failures\n432 examples, 2 failures, 3 pending\n"),
                         (432, 427, 2, 3, 0))
        self.assertEqual(counts("mq", "432 examples, 0 failures\n"), (432, 0, 0, 0, 0))
        self.assertEqual(counts("mq", ""), (0, 0, 0, 0, 0))

    def test_custom(self):
        self.assertEqual(counts("openbsd", "OpenBSD cases: 3\nok   A\nFAIL B\nSKIP C\n"),
                         (3, 1, 1, 0, 1))
        self.assertEqual(counts("lifecycle", "Native package lifecycle passed for x"), (1, 0, 1, 0, 0))

    def test_gate(self):
        identity = dict(suite="chat", commit="a" * 40, channel="stable", arch="amd64", run="7")
        result = dict(identity, executed=400, passed=400, discovered=400, seconds=4,
                      pending=0, failed=0, skipped=0, missing=0, exit=0,
                      kernel="OpenBSD 8.0 GENERIC", sandbox=sandbox("chat"))
        validate(result, identity)
        for key in ("discovered", "executed", "passed", "pending", "failed", "skipped",
                    "missing", "exit", "commit", "arch", "run", "sandbox"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                validate(dict(result, **{key: 1}), identity)


if __name__ == "__main__":
    unittest.main()
