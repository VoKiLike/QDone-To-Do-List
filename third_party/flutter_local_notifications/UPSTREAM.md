# Upstream and local changes

Runtime package: flutter_local_notifications 19.5.0, downloaded from
https://pub.dev/api/archives/flutter_local_notifications-19.5.0.tar.gz
SHA-256: 19ffb0a8bb7407875555e5e98d7343a633bb73707bae6c6a5f37c90014077875
(the hash pinned by QDone 1.0.3 before the local dependency).

Copyright and redistribution conditions are in the unmodified LICENSE.
The standalone example app and root Dart test fixtures are not required by
the runtime package and are not vendored. Android test sources remain intact.

QDone changes are confined to the Android receiver hook and two small
QDone-specific helper classes/methods. The upstream AlarmManager registration,
notification presentation, PendingIntent identity, boot receiver,
one-shot cache removal, and Dart/Apple implementation are not replaced.
The hook requests a queue refill after a QDone one-shot has been posted and
removed from the plugin ledger. The coordinator lease serializes QDone's
scheduler passes across Flutter engines and is released on engine detach.
Do not update this pin without reapplying and reviewing the patch.
