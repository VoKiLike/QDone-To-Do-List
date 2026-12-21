# Task-list status marks

Cards use four original vector silhouettes on a shared 24-unit grid: an open
ring for a current task, a warm rounded warning diamond for an overdue task,
a checkbox for a completed task, and a neutral tray for an archived task.
The future section uses a calendar outline. Text, glyph geometry and accessible
action labels reinforce status without requiring color. The active theme still
supplies the foreground and accents; the marks do not recolor the card surface.

Visual references were [Linear Mobile's issue rows](https://linear.app/changelog/2025-04-03-collapsed-issue-history)
for compact grouping, and [Things Dark Mode](https://culturedcode.com/things/blog/2018/12/dark-mode-for-ios/)
for keeping one quiet visual hierarchy across palettes. No third-party artwork
or icon assets are used. The status, expand and open controls keep a 48 logical-pixel hit area
even when their painted mark scales. Reduced motion skips the scale and rotation.

Each keyed task row already has a repaint boundary. The lazy sliver delegate
no longer adds a duplicate boundary around it. This does not change paging,
render admission, task state or completion/checklist data.
