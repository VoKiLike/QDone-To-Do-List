import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from widget_trace_report import START, COMMIT, REQUEST, summarize


def marker(name, ts, tid=1, **rest):
    return dict(name=name, ts=ts, pid=1, tid=tid, ph='i', **rest)


class WidgetTraceReportTest(unittest.TestCase):
    def test_orders_within_lane_and_sets_ms(self):
        events = [marker(START, 1), marker(COMMIT, 10001), marker(REQUEST, 34001),
                  marker(START, 2000, tid=2), marker(COMMIT, 3000, tid=2), marker(REQUEST, 4000, tid=2)]
        r = summarize({'traceEvents': list(reversed(events))})
        self.assertEqual(2, r['complete_callbacks'])
        self.assertEqual({'p50': 1, 'p95': 10, 'max': 10}, r['callback_to_sqlite_ms'])
        self.assertEqual(24, r['sqlite_to_redraw_request_ms']['p95'])
        self.assertEqual(34, r['callback_to_redraw_request_ms']['p95'])

    def test_overlap_truncation_and_stale_tap_are_not_samples(self):
        names = [COMMIT, REQUEST, START, START, COMMIT, COMMIT, REQUEST, REQUEST, START, REQUEST, START]
        r = summarize([marker(name, ts) for ts, name in enumerate(names)])
        self.assertEqual(0, r['complete_callbacks'])
        self.assertIsNone(r['callback_to_redraw_request_ms'])
        self.assertGreater(r['partial_or_ambiguous_markers'], 0)

    def test_no_user_data_or_other_phases_in_output(self):
        events = [marker(START, 1, args={'title': 'private note'}), marker(COMMIT, 2), marker(REQUEST, 3)]
        for name in (START, COMMIT, REQUEST):
            events += [dict(name=name, ts=20, pid=3, ph='B'), marker(name, float('nan'))]
        r = summarize(events)
        self.assertEqual(1, r['complete_callbacks'])
        self.assertNotIn('private note', str(r))
        with self.assertRaises(ValueError):
            summarize({'unexpected': []})
