# deletion-request-rails

A personal Ruby on Rails lab for processing synthetic data-deletion requests. An HTTP request opens a case, a separate Active Job worker deletes matching sample rows in PostgreSQL, and an HTML status page shows when the case was queued and completed. I built it to practice Rails outside my paid work.

## Run locally

Use Make and Docker Compose v2 or rootless Podman with Compose. The images supply Ruby, Rails and PostgreSQL.

```sh
make up
curl -i --json '{"subject_ref":"sample-0001"}' \
  -H 'Idempotency-Key: req-demo' http://127.0.0.1:3000/requests
```

The first submission returns `201 Created` and a `Location` such as `/requests/1`. Open that path on `http://127.0.0.1:3000` to read the timeline. Append `.json` for its machine-readable form. On a fresh database, `sample-0001` has two rows and `sample-0002` has one. After the worker finishes, the first case lists two deleted rows.

Repeat the same command to get `200 OK` and the original location. Reusing the key for a different synthetic subject returns `409 Conflict`. Intake accepts JSON with a subject matching `sample-` plus four digits. A key begins with `req-`, followed by up to 40 lowercase letters, digits or hyphens, starting with a letter or digit.

`make down` stops the stack and preserves its database volume. The API port binds to loopback. Set `LAB_PORT=3001` to choose another port or `COMPOSE="podman compose"` to choose Podman explicitly.

## What the tests prove

Run `make test` with Python 3, Make and Compose. It builds the app, starts PostgreSQL in a separate Compose project and runs the same verification as the [CI workflow](.github/workflows/ci.yml). The test stack and its volume are removed on exit.

| Check | Evidence |
| --- | --- |
| 7 request and transaction tests | Intake commits a case, a queued event and one Solid Queue job together. Repeated keys, conflicting subjects, invalid input, a transaction rollback and HTML and JSON status reads are covered. |
| 4 Active Job tests | The worker deletes only the requested subject's rows, including the zero-row case. A database constraint deliberately rejects a completion receipt. The deletion rolls back, a retry succeeds and redelivery leaves later rows intact. |
| 1 process restart scenario | Four concurrent HTTP submissions produce one case and one queued job. PostgreSQL restarts and the API container is replaced before the worker starts. After completion, the API and worker are replaced again. A second real queue delivery preserves the original history and a newly inserted sample row. |

The worker locks the case row while it checks for completion, deletes the matching sample rows and writes its receipt. PostgreSQL commits those changes together. The [design notes](docs/INTERVIEW_NOTES.md) explain the queue placement and the scope of the idempotency key.

## Limits

One local PostgreSQL database owns the case history, job queue and disposable sample rows. The lab handles invented subject IDs only. It has no identity verification, external deletion connectors, backup erasure or compliance certification. It has never handled a real deletion request or run in production.

## License

[MIT](LICENSE). The [queue migration](db/migrate/20261201000001_install_solid_queue.rb) includes schema definitions from Solid Queue under its [MIT license](db/migrate/SOLID_QUEUE_LICENSE).
