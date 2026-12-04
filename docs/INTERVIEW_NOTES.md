# Case lifecycle

## What happens if two requests arrive together?

PostgreSQL enforces a unique index on `request_key`. Rails uses `create_or_find_by!` inside the intake transaction. Only the insertion writes the queued event and enqueues the job. A request that finds the existing key checks the original subject. A different key represents a separate case, even for the same subject.

## Where is the durable queue?

Solid Queue shares the app's PostgreSQL database and connection pool. `FulfillDeletionJob` explicitly disables deferred enqueue after commit. The queue record, case and first event therefore participate in one transaction. A request test rolls that transaction back and checks all three tables. Moving the queue to another database would break that guarantee.

## What happens on redelivery?

The worker takes a PostgreSQL row lock on the case. A completed event is its receipt. If that receipt exists, the worker returns before touching any rows. Otherwise it deletes the matching synthetic rows and writes the count in one transaction. A unique index also limits the history to one event of each state per case.

A receipt write failure rolls back the delete. The job suite injects that failure with a temporary database constraint, removes it and retries. The process test separately exercises delivery through a live Solid Queue worker, including a replay after both application containers have been replaced. The application retries database deadlocks up to three attempts. Other failures can require an explicit redelivery.

## Why keep a status history after deletion?

The sample rows contain invented labels. The separate case events retain the synthetic subject reference through their case, timestamps and the deletion count. Status reads order the stored events and take the current state from the last event. In a real erasure service, the retention and access rules for this evidence would be separate design decisions.
