import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.Test;

(:test, :regular)
function rescoreKeepsSameDayReplacement(logger as Test.Logger) as Boolean {
    var old = new HrvModels.DailyRecord();
    old.date = "2026-01-03";
    old.ts = 1767423600;
    old.rmssd = 35.0f;
    old.lnRmssd = 3.55535f;
    var worker = new HistoryStore.MetricRescorer(
        [old] as Array<HrvModels.DailyRecord>, HrvModels.METRIC_LN_RMSSD
    );
    HistoryStore._rescorer = worker;

    // A second reading replaces the first between timer ticks.
    var newer = new HrvModels.DailyRecord();
    newer.date = old.date;
    newer.ts = old.ts + 600;
    newer.rmssd = 70.0f;
    newer.lnRmssd = 4.2485f;
    newer.score = 8.5f;
    newer.advice = HrvModels.ADVICE_GREEN;
    HistoryStore.saveAll([newer] as Array<HrvModels.DailyRecord>);

    worker.step();
    var latest = HistoryStore.getLatest();
    var released = HistoryStore._rescorer == null;
    Storage.deleteValue(HistoryStore.STORAGE_KEY);
    Storage.deleteValue(HistoryStore.GLANCE_KEY);
    Storage.deleteValue(AppConfig.SCORED_METRIC_STORE);
    Test.assertMessage(latest != null && latest.ts == newer.ts
        && latest.score == newer.score && latest.advice == newer.advice,
        "the old result must not replace the new score or advice");
    return released;
}
