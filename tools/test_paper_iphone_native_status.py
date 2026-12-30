"""Parser unit checks. Real log excerpts are attribution-only; no native credit."""
import tempfile
import unittest
from pathlib import Path
from paper_iphone_native_status import native_log_success,native_iphone_pipeline_pass,native_iphone_pass

# Exact success lines from official artifact 18264224798, 7ca9838 D compact.
ACTUAL_EXECUTE = """Test Case '-[GrapseeNotesUITests.PaperBatchDJourneyUITests testNativePaperCompactAccessibility]' passed (448.606 seconds).
Test Suite 'PaperBatchDJourneyUITests' passed at 2026-12-30 18:13:50.534.
    Executed 1 test, with 0 failures (0 unexpected) in 448.606 (448.608) seconds
Test Suite 'GrapseeNotesUITests.xctest' passed at 2026-12-30 18:13:50.536.
    Executed 1 test, with 0 failures (0 unexpected) in 448.606 (448.610) seconds
Test Suite 'Selected tests' passed at 2026-12-30 18:13:50.537.
    Executed 1 test, with 0 failures (0 unexpected) in 448.606 (448.616) seconds
** TEST EXECUTE SUCCEEDED **
"""
# Exact failure result excerpt from official artifact 18264107815, B reader.
ACTUAL_FAILURE = """Test Case '-[GrapseeNotesUITests.PaperBatchBJourneyUITests testNativePaperReaderJourney]' failed (547.566 seconds).
    Executed 1 test, with 1 failure (0 unexpected) in 547.566 (547.575) seconds
** TEST EXECUTE FAILED **
"""


class AppleNativeStatusTest(unittest.TestCase):
    def test_actual_execute_marker(self):
        self.assertTrue(native_log_success(ACTUAL_EXECUTE))

    def test_ordinary_exact_success_marker_also_supported(self):
        self.assertTrue(native_log_success(ACTUAL_EXECUTE.replace("TEST EXECUTE SUCCEEDED","TEST SUCCEEDED")))

    def test_actual_failure_and_false_success_markers_rejected(self):
        self.assertFalse(native_log_success(ACTUAL_FAILURE))
        for text in (ACTUAL_FAILURE.replace("TEST EXECUTE FAILED","TEST EXECUTE SUCCEEDED"),
                     ACTUAL_EXECUTE+"** TEST EXECUTE FAILED **\n",
                     ACTUAL_EXECUTE+"** TEST SUCCEEDED **\n",
                     ACTUAL_EXECUTE.replace("** TEST EXECUTE SUCCEEDED **","prefix ** TEST EXECUTE SUCCEEDED ** suffix"),
                     "** TEST EXECUTE SUCCEEDED **\n",
                     ACTUAL_EXECUTE.replace("1 test, with 0 failures","2 tests, with 0 failures"),
                     ACTUAL_EXECUTE.replace("passed (448.606 seconds)","skipped (448.606 seconds)")):
            self.assertFalse(native_log_success(text),text)

    def test_strict_real_exit_and_later_scope_status_required(self):
        with tempfile.TemporaryDirectory(prefix="synthetic-marker-only-") as d:
            root=Path(d);(root/"test.log").write_text(ACTUAL_EXECUTE);(root/"status.txt").write_text("0")
            self.assertFalse(native_iphone_pass(root)) # old marker false-negative cannot be backfilled
            pipeline=root/"xcodebuild-pipeline-status.txt";pipeline.write_text("65")
            self.assertFalse(native_iphone_pipeline_pass(root))
            pipeline.write_text("0")
            self.assertTrue(native_iphone_pipeline_pass(root));self.assertTrue(native_iphone_pass(root))
            (root/"status.txt").write_text("1")
            self.assertTrue(native_iphone_pipeline_pass(root));self.assertFalse(native_iphone_pass(root))


if __name__=="__main__":unittest.main()
