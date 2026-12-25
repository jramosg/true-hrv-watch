import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

class QuestionnaireDelegate extends WatchUi.BehaviorDelegate {
    private var _view as QuestionnaireView;
    private var _result as HrvModels.HrvMeasurementResult;
    private var _fitSaved as Boolean;

    private var _step as Number = 0;
    private var _values as Array<Number> = [3, 2, 2, 2, 3] as Array<Number>;
    private var _askMask as Number = AppConfig.ASK_ALL;
    private var _tagsMask as Number = 0;
    private var _customToggles as Array = [] as Array;
    private var _customToggleMask as Number = 0;
    private var _finalized as Boolean = false;

    public function initialize(
        view as QuestionnaireView,
        result as HrvModels.HrvMeasurementResult,
        fitSaved as Boolean
    ) {
        BehaviorDelegate.initialize();
        _view = view;
        _result = result;
        _fitSaved = fitSaved;

        _askMask = AppConfig.getCheckinAskMask();
        _customToggles = AppConfig.getCustomToggles();
        var slots = AppConfig.getCustomSlots();
        var steps = [] as Array<Number>;
        for (var i = 0; i < 5; i++) {
            if ((_askMask & (1 << i)) != 0) { steps.add(i); }
        }
        var cSel = [] as Array<Number>;
        for (var i = 0; i < slots.size(); i++) {
            steps.add(5 + i);
            cSel.add(0);
        }
        _view.configureSteps(steps, slots, cSel, _values);
    }

    public function hasSteps() as Boolean {
        return _view.steps.size() > 0;
    }

    private function adjust(delta as Number) as Boolean {
        if (_view.steps.size() == 0) { return true; }
        var stepId = _view.steps[_step];
        if (stepId < 5) {
            var nv = _values[stepId] + delta;
            if (nv >= 1 && nv <= 5) {
                _values[stepId] = nv;
                WatchUi.requestUpdate();
            }
        } else {
            var si = stepId - 5;
            var maxSel = ((_view.customSlots[si] as Array)[2] as Array).size();
            var nv = _view.customSel[si] + delta;
            if (nv >= 0 && nv <= maxSel) {
                _view.customSel[si] = nv;
                WatchUi.requestUpdate();
            }
        }
        return true;
    }

    public function onPreviousPage() as Boolean { return adjust(1); }
    public function onNextPage() as Boolean { return adjust(-1); }

    public function onSelect() as Boolean {
        if (_step + 1 < _view.steps.size()) {
            _step += 1;
            _view.setStepAndValue(_step, _values);
        } else {
            openTagsMenu();
        }
        return true;
    }

    public function onBack() as Boolean {
        if (_step > 0) {
            _step -= 1;
            _view.setStepAndValue(_step, _values);
            return true;
        }
        promptSkipConfirmation();
        return true;
    }

    public function onMenu() as Boolean {
        promptSkipConfirmation();
        return true;
    }

    protected function promptSkipConfirmation() as Void {
        WatchUi.pushView(
            new WatchUi.Confirmation(
                Application.loadResource(Rez.Strings.QuestSkipConfirm) as String
            ),
            new SkipConfirmDelegate(self),
            WatchUi.SLIDE_LEFT
        );
    }

    public function onSkipConfirmed() as Void {
        _view.runWhenVisible(method(:finishSkip));
    }

    public function finishSkip() as Void {
        finalizeAndOpenSummary(0, false);
    }

    public function onTagsBack() as Void {
        if (!hasSteps()) {
            _view.runWhenVisible(method(:finishSkip));
        }
    }

    public function getStep() as Number {
        return _step;
    }

    public function getValues() as Array<Number> {
        return _values;
    }

    public function openTagsMenu() as Void {
        var menu = new WatchUi.Menu2({ :title => Application.loadResource(Rez.Strings.QuestTagsTitle) as String });
        menu.addItem(new WatchUi.MenuItem(Application.loadResource(Rez.Strings.TagDone) as String, null, :save_top, null));
        for (var i = 0; i < _customToggles.size(); i++) {
            var tg = _customToggles[i] as Array;
            var sub = (tg.size() >= 4 && tg[3] == 1)
                ? (Application.loadResource(Rez.Strings.QuestPrevDay) as String)
                : null;
            menu.addItem(new WatchUi.ToggleMenuItem(tg[1] as String, sub, i, (_customToggleMask & (1 << i)) != 0, null));
        }
        menu.addItem(new WatchUi.ToggleMenuItem("Alcohol", null, :tag_alc, (_tagsMask & HrvModels.TAG_ALCOHOL) != 0, null));
        menu.addItem(new WatchUi.ToggleMenuItem(Application.loadResource(Rez.Strings.TagSick) as String, null, :tag_sick, (_tagsMask & HrvModels.TAG_SICK) != 0, null));
        menu.addItem(new WatchUi.ToggleMenuItem(Application.loadResource(Rez.Strings.TagTravel) as String, null, :tag_trv, (_tagsMask & HrvModels.TAG_TRAVEL) != 0, null));
        menu.addItem(new WatchUi.ToggleMenuItem(Application.loadResource(Rez.Strings.TagHardTrain) as String, null, :tag_hard, (_tagsMask & HrvModels.TAG_HARD_TRAIN) != 0, null));
        menu.addItem(new WatchUi.ToggleMenuItem(Application.loadResource(Rez.Strings.TagLateMeal) as String, null, :tag_meal, (_tagsMask & HrvModels.TAG_LATE_MEAL) != 0, null));
        menu.addItem(new WatchUi.ToggleMenuItem(Application.loadResource(Rez.Strings.TagCaffeine) as String, null, :tag_caff, (_tagsMask & HrvModels.TAG_CAFFEINE) != 0, null));
        menu.addItem(new WatchUi.ToggleMenuItem(Application.loadResource(Rez.Strings.TagInjury) as String, null, :tag_inj, (_tagsMask & HrvModels.TAG_INJURY) != 0, null));
        menu.addItem(new WatchUi.ToggleMenuItem(Application.loadResource(Rez.Strings.TagCycle) as String, null, :tag_cyc, (_tagsMask & HrvModels.TAG_CYCLE) != 0, null));
        menu.addItem(new WatchUi.ToggleMenuItem(Application.loadResource(Rez.Strings.TagLowIntake) as String, null, :tag_fuel, (_tagsMask & HrvModels.TAG_LOW_INTAKE) != 0, null));
        menu.addItem(new WatchUi.MenuItem(Application.loadResource(Rez.Strings.TagDone) as String, null, :save_bot, null));

        WatchUi.pushView(menu, new TagsMenuDelegate(self), WatchUi.SLIDE_LEFT);
    }

    public function setTagsMask(mask as Number) as Void {
        _tagsMask = mask;
    }

    public function getTagsMask() as Number {
        return _tagsMask;
    }

    public function getCustomToggles() as Array {
        return _customToggles;
    }

    public function setCustomToggleMask(mask as Number) as Void {
        _customToggleMask = mask;
    }

    public function getCustomToggleMask() as Number {
        return _customToggleMask;
    }

    public function collectCustomFields() as Dictionary<String, Object> {
        var cf = {} as Dictionary<String, Object>;
        var slots = _view.customSlots;
        for (var i = 0; i < slots.size(); i++) {
            var sel = _view.customSel[i];
            if (sel > 0) {
                var slot = slots[i] as Array;
                var opts = slot[2] as Array;
                if (sel <= opts.size()) {
                    cf.put(slot[0] as String, (opts[sel - 1] as Array)[1] as Object);
                }
            }
        }
        for (var i = 0; i < _customToggles.size(); i++) {
            if ((_customToggleMask & (1 << i)) != 0) {
                var tg = _customToggles[i] as Array;
                var code = tg[0] as String;
                if (!cf.hasKey(code)) {
                    cf.put(code, tg[2] as Object);
                }
            }
        }
        return cf;
    }

    public static function finalizeDirect(
        result as HrvModels.HrvMeasurementResult,
        fitSaved as Boolean
    ) as Void {
        var now = Time.now();
        var rec = HrvModels.DailyRecord.fromResult(result, now);
        rec.tags = 0;

        var history = HistoryStore.loadAll();
        var status = BaselineEngine.evaluate(rec, history);
        rec.score = status.score;
        result.score = status.score;
        rec.advice = status.adviceCode;
        rec.synced = false;

        HistoryStore.saveRecordInto(history, rec);
        Cloud.go(Cloud.OP_ENQUEUE, rec, result);

        var sView = new SummaryView(result, rec, status, fitSaved);
        var sDelegate = new SummaryDelegate(sView);
        WatchUi.switchToView(sView, sDelegate, WatchUi.SLIDE_LEFT);
    }

    public function finalizeAndOpenSummary(tagsMask as Number, includeSubjective as Boolean) as Void {
        if (_finalized) {
            return;
        }
        _finalized = true;
        var now = Time.now();
        var rec = HrvModels.DailyRecord.fromResult(_result, now);

        if (includeSubjective) {
            if ((_askMask & AppConfig.ASK_SLEEP) != 0) { rec.sleep = _values[0]; }
            if ((_askMask & AppConfig.ASK_FATIGUE) != 0) { rec.fatigue = _values[1]; }
            if ((_askMask & AppConfig.ASK_SORENESS) != 0) { rec.soreness = _values[2]; }
            if ((_askMask & AppConfig.ASK_STRESS) != 0) { rec.stress = _values[3]; }
            if ((_askMask & AppConfig.ASK_COND) != 0) { rec.cond = _values[4]; }
            var cf = collectCustomFields();
            if (cf.size() > 0) {
                rec.customFields = cf;
            }
        }
        rec.tags = tagsMask;

        var history = HistoryStore.loadAll();
        var status = BaselineEngine.evaluate(rec, history);
        rec.score = status.score;
        _result.score = status.score;
        rec.advice = status.adviceCode;
        rec.synced = false;

        HistoryStore.saveRecordInto(history, rec);
        Cloud.go(Cloud.OP_ENQUEUE, rec, _result);

        var sView = new SummaryView(_result, rec, status, _fitSaved);
        var sDelegate = new SummaryDelegate(sView);
        WatchUi.switchToView(sView, sDelegate, WatchUi.SLIDE_LEFT);
    }
}

class TagsMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _parent as QuestionnaireDelegate;

    public function initialize(parent as QuestionnaireDelegate) {
        Menu2InputDelegate.initialize();
        _parent = parent;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :save_top || id == :save_bot) {
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
            _parent.finalizeAndOpenSummary(_parent.getTagsMask(), true);
            return;
        }

        if (item instanceof WatchUi.ToggleMenuItem) {
            var toggle = item as WatchUi.ToggleMenuItem;
            if (id instanceof Number) {
                var cmask = _parent.getCustomToggleMask();
                var cbit = 1 << (id as Number);
                if (toggle.isEnabled()) {
                    cmask = cmask | cbit;
                } else {
                    cmask = cmask & (~cbit);
                }
                _parent.setCustomToggleMask(cmask);
            } else {
                var mask = _parent.getTagsMask();
                var bit = bitForId(id);
                if (toggle.isEnabled()) {
                    mask = mask | bit;
                } else {
                    mask = mask & (~bit);
                }
                _parent.setTagsMask(mask);
            }
        }
    }

    public function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        _parent.onTagsBack();
    }

    private function bitForId(id as Object?) as Number {
        if (id == :tag_alc) { return HrvModels.TAG_ALCOHOL; }
        if (id == :tag_sick) { return HrvModels.TAG_SICK; }
        if (id == :tag_trv) { return HrvModels.TAG_TRAVEL; }
        if (id == :tag_hard) { return HrvModels.TAG_HARD_TRAIN; }
        if (id == :tag_meal) { return HrvModels.TAG_LATE_MEAL; }
        if (id == :tag_caff) { return HrvModels.TAG_CAFFEINE; }
        if (id == :tag_inj) { return HrvModels.TAG_INJURY; }
        if (id == :tag_cyc) { return HrvModels.TAG_CYCLE; }
        if (id == :tag_fuel) { return HrvModels.TAG_LOW_INTAKE; }
        return 0;
    }
}

class SkipConfirmDelegate extends WatchUi.ConfirmationDelegate {
    private var _parent as QuestionnaireDelegate?;

    public function initialize(parent as QuestionnaireDelegate) {
        ConfirmationDelegate.initialize();
        _parent = parent;
    }

    public function onResponse(response as WatchUi.Confirm) as Boolean {
        var parent = _parent;
        _parent = null;
        if (response == WatchUi.CONFIRM_YES && parent != null) {
            parent.onSkipConfirmed();
        }
        return true;
    }
}
