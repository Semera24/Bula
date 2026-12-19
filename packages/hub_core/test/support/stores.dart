import 'dart:io';

import 'package:hub_core/hub_core.dart';

/// `HUB_STORE=sqlite dart test` runs the hub suites on SQLite; the default
/// is the spike JSON journal. CI runs both (scripts/check.ps1).
final bool useSqlite = Platform.environment['HUB_STORE'] == 'sqlite';

/// Storage at [journalPath] (`.jsonl`), or the SQLite file beside it.
HubStore storeAt(String journalPath) => useSqlite
    ? SqliteHubStore.open(journalPath.replaceAll(RegExp(r'\.jsonl$'), '.db'))
    : JournalHubStore.open(journalPath);
