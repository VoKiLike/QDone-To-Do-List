# Task details

The existing full-screen action on a task card and legacy `qdone://task/<id>`,
`qdone://focus/<id>` and `/focus/<id>` links open the details page. Checklists
are visible without expanding a panel. Parent completion, restore, snooze and
reschedule still use the same task mutation API. The portrait action bar stays
visible; on short viewports with large text it scrolls with the content.

The history chart is for enabled repeating rules. Daily/hourly/minute rules use
the current and six preceding local days; weekly rules use six Monday-based
calendar weeks; monthly and yearly rules use six months and five years,
respectively. It counts only rows from `task_completion_records` for this
parent task, bucketed by when completion was marked, not by scheduled date.
Today's records already appear in the current group. Neutral gaps represent an
absence of recorded marks, not a missed target. No history is constructed from
a legacy task's last-completion timestamp or projected future occurrences.
There is no chart for one-off tasks or a recent window without saved marks.

The old “next step” interface is gone. Text already stored on the device is not
rewritten or deleted; it remains readable/selectable in «Подробности».
