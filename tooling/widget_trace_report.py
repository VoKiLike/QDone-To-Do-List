#!/usr/bin/env python3
"""Summarize anonymous QDone callback stages from an exported Chrome trace (microseconds)."""
from __future__ import annotations

import argparse
import json
from math import ceil, isfinite
from pathlib import Path

START = 'qdone.widget callback received'
COMMIT = 'qdone.widget sqlite committed'
REQUEST = 'qdone.widget snapshot redraw requested'
STAGES = (START, COMMIT, REQUEST)


def summarize(data: object) -> dict:
    records = data.get('traceEvents') if isinstance(data, dict) else data
    if not isinstance(records, list):
        raise ValueError('Expected an array or an object containing a traceEvents array')
    groups: dict[tuple, list[tuple[float, str]]] = {}
    for event in records:
        if not isinstance(event, dict) or event.get('name') not in STAGES:
            continue
        ts = event.get('ts')
        if isinstance(ts, bool) or not isinstance(ts, (int, float)) or not isfinite(ts):
            continue
        # developer.Timeline.instantSync marks produce instant events; a B/E pair
        # with the same label would double-count if accepted here.
        if event.get('ph') not in ('I', 'i', 'n'):
            continue
        groups.setdefault((event.get('pid'), event.get('tid')), []).append((ts, event['name']))

    samples: list[tuple[float, float, float]] = []
    partial_or_ambiguous = 0
    for events in groups.values():
        # Do not silently match concurrent starts with another task's commit.
        # An overlap invalidates the region until all outstanding draws return;
        # denied/stale callbacks or a truncated trace can thus lose samples,
        # which is preferable to a fake fast/slow result.
        started = None
        committed = None
        outstanding = 0
        for ts, name in sorted(events, key=lambda x: x[0]):
            if name == START:
                outstanding += 1
                if outstanding == 1:
                    started, committed = ts, None
                else:
                    started, committed = None, None
                    partial_or_ambiguous += 1
                continue
            if name == COMMIT:
                if outstanding == 1 and started is not None and committed is None:
                    committed = ts
                else:
                    started, committed = None, None
                    partial_or_ambiguous += 1
                continue
            if outstanding == 1 and started is not None and committed is not None:
                samples.append(((committed - started)/1000, (ts - committed)/1000, (ts - started)/1000))
            else:
                partial_or_ambiguous += 1
            outstanding = max(0, outstanding - 1)
            started, committed = None, None
        partial_or_ambiguous += outstanding

    def quantiles(index):
        values = sorted(x[index] for x in samples)
        if not values:
            return None
        return {key: round(values[ceil(len(values)*p)-1], 3)
                for key, p in [('p50', .5), ('p95', .95), ('max', 1)]}

    return {'complete_callbacks': len(samples), 'partial_or_ambiguous_markers': partial_or_ambiguous,
            'callback_to_sqlite_ms': quantiles(0), 'sqlite_to_redraw_request_ms': quantiles(1),
            'callback_to_redraw_request_ms': quantiles(2)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('trace', type=Path)
    args = parser.parse_args()
    try:
        report = summarize(json.loads(args.trace.read_text(encoding='utf-8')))
    except (OSError, ValueError) as exc:
        parser.exit(2, f'Invalid trace: {exc}\n')
    print(json.dumps(report, indent=2))
    if report['complete_callbacks'] == 0:
        parser.exit(1, 'No complete callback trace; this is not a zero-latency result.\n')


if __name__ == '__main__':
    main()
