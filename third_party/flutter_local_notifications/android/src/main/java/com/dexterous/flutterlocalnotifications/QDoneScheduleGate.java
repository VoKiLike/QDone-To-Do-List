package com.dexterous.flutterlocalnotifications;

import java.util.ArrayDeque;
import java.util.Iterator;
import java.util.function.LongConsumer;

/**
 * Process-local, nonblocking lease over QDone's complete reconcile/clear pass.
 * Each Flutter engine has its own MethodChannel instance; OS alarms and the
 * plugin ledger belong to the same application process. Do not lock SQLite
 * during Android calls. The engine is the owner, so detach can release a
 * stopped engine's lease without waiting for a dead Dart isolate.
 */
public final class QDoneScheduleGate {
  private final ArrayDeque<Request> waiting = new ArrayDeque<>();
  private Request active;
  private long nextToken = 1;

  public synchronized void acquire(Object owner, LongConsumer granted) {
    waiting.addLast(new Request(owner, nextToken++, granted));
    grantNext();
  }

  public synchronized boolean release(Object owner, long token) {
    if (active == null || active.owner != owner || active.token != token) return false;
    active = null;
    grantNext();
    return true;
  }

  public synchronized void detach(Object owner) {
    Iterator<Request> iterator = waiting.iterator();
    while (iterator.hasNext()) {
      if (iterator.next().owner == owner) iterator.remove();
    }
    if (active != null && active.owner == owner) active = null;
    grantNext();
  }

  private void grantNext() {
    while (active == null && !waiting.isEmpty()) {
      active = waiting.removeFirst();
      try {
        active.granted.accept(active.token);
      } catch (RuntimeException engineGone) {
        // A dead messenger cannot retain a lease and block unrelated engines.
        active = null;
      }
    }
  }

  private static final class Request {
    final Object owner;
    final long token;
    final LongConsumer granted;
    Request(Object owner, long token, LongConsumer granted) {
      this.owner = owner;
      this.token = token;
      this.granted = granted;
    }
  }
}
