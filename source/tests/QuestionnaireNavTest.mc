import Toybox.Lang;
import Toybox.Test;
import Toybox.WatchUi;

// Unit tests for multi-step Back navigation, MENU skip shortcut, and
// visibility-safe skip confirmation in QuestionnaireView / QuestionnaireDelegate.
// Run with ./scripts/test-watch.sh.

(:test)
class QuestionnaireNavSpyDelegate extends QuestionnaireDelegate {
    public var promptCount as Number = 0;
    public var finalizeCount as Number = 0;
    public var lastTags as Number = -1;
    public var lastIncludeSubjective as Boolean = true;

    public function initialize(view as QuestionnaireView, result as HrvModels.HrvMeasurementResult) {
        QuestionnaireDelegate.initialize(view, result, false);
    }

    protected function promptSkipConfirmation() as Void {
        promptCount += 1;
    }

    public function finalizeAndOpenSummary(tagsMask as Number, includeSubjective as Boolean) as Void {
        finalizeCount += 1;
        lastTags = tagsMask;
        lastIncludeSubjective = includeSubjective;
    }
}

(:test)
function questionnaireBackStepsThroughQuestionsAndPreservesValues(logger as Test.Logger) as Boolean {
    var result = new HrvModels.HrvMeasurementResult();
    var view = new QuestionnaireView(result);
    var del = new QuestionnaireNavSpyDelegate(view, result);

    // Step 0: default 3 -> +2 = 5
    del.onPreviousPage();
    del.onPreviousPage();
    del.onSelect();

    // Step 1: default 2 -> +1 = 3
    del.onPreviousPage();
    del.onSelect();

    // Step 2: default 2 -> -1 = 1
    del.onNextPage();
    del.onSelect();

    // Step 3: default 2 -> +2 = 4
    del.onPreviousPage();
    del.onPreviousPage();
    del.onSelect();

    // Step 4: default 3 -> -2 = 1
    del.onNextPage();
    del.onNextPage();

    Test.assertMessage(del.getStep() == 4, "reached step 4");
    Test.assertMessage(del.promptCount == 0 && del.finalizeCount == 0, "no prompt/finalize while stepping forward");

    // Step back 4 -> 3 -> 2 -> 1 -> 0
    for (var expected = 3; expected >= 0; expected -= 1) {
        Test.assertMessage(del.onBack(), "onBack handled");
        Test.assertMessage(del.getStep() == expected, "decremented to step " + expected.toString());
        Test.assertMessage(del.promptCount == 0 && del.finalizeCount == 0, "no prompt/finalize while stepping back");
    }

    var vals = del.getValues();
    Test.assertMessage(
        vals[0] == 5 && vals[1] == 3 && vals[2] == 1 && vals[3] == 4 && vals[4] == 1,
        "edited values preserved across back navigation"
    );

    // BACK on step 0 prompts confirmation instead of finalizing
    del.onBack();
    Test.assertMessage(del.getStep() == 0, "step remains 0 on BACK prompt");
    Test.assertMessage(del.promptCount == 1 && del.finalizeCount == 0, "BACK on step 0 prompts once");

    // MENU on an intermediate step also prompts confirmation
    del.onSelect();
    del.onSelect();
    Test.assertMessage(del.getStep() == 2, "advanced to step 2");
    del.onMenu();
    Test.assertMessage(del.getStep() == 2, "step remains 2 on MENU prompt");
    Test.assertMessage(del.promptCount == 2 && del.finalizeCount == 0, "MENU prompts confirmation");

    return true;
}

(:test)
function questionnaireSkipConfirmationHandlesBothPopOrders(logger as Test.Logger) as Boolean {
    var resultA = new HrvModels.HrvMeasurementResult();
    var viewA = new QuestionnaireView(resultA);
    var delA = new QuestionnaireNavSpyDelegate(viewA, resultA);

    // CONFIRM_NO must never finalize
    new SkipConfirmDelegate(delA).onResponse(WatchUi.CONFIRM_NO);
    Test.assertMessage(delA.finalizeCount == 0, "CONFIRM_NO does not finalize");

    // Order A: Confirmation pops AFTER onResponse (view is hidden during onResponse)
    viewA.onShow();
    viewA.onHide();
    var confirmA = new SkipConfirmDelegate(delA);
    confirmA.onResponse(WatchUi.CONFIRM_YES);
    Test.assertMessage(delA.finalizeCount == 0, "deferred while hidden");
    confirmA.onResponse(WatchUi.CONFIRM_YES);
    Test.assertMessage(delA.finalizeCount == 0, "duplicate CONFIRM_YES ignored while hidden");
    viewA.onShow();
    Test.assertMessage(
        delA.finalizeCount == 1 && delA.lastTags == 0 && !delA.lastIncludeSubjective,
        "deferred skip runs once on onShow with (0, false)"
    );

    // Order B: Confirmation pops BEFORE onResponse (view is already visible)
    var resultB = new HrvModels.HrvMeasurementResult();
    var viewB = new QuestionnaireView(resultB);
    var delB = new QuestionnaireNavSpyDelegate(viewB, resultB);
    viewB.onShow();
    var confirmB = new SkipConfirmDelegate(delB);
    confirmB.onResponse(WatchUi.CONFIRM_YES);
    Test.assertMessage(
        delB.finalizeCount == 1 && delB.lastTags == 0 && !delB.lastIncludeSubjective,
        "immediate skip runs once when visible with (0, false)"
    );
    confirmB.onResponse(WatchUi.CONFIRM_YES);
    Test.assertMessage(delB.finalizeCount == 1, "duplicate CONFIRM_YES ignored when visible");

    return true;
}
