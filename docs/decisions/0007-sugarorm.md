# ADR 0007: SugarORM maps each table to an immutable schema, writes through class changesets and keys records by a UUIDv7 the application mints

Date: 2026-09-27

Status: accepted.

## Context

An application needs pure schemas, association safety at compile time, explicit changesets and typed SQL, and Crystal cannot express a `preload` whose return type depends on a symbol's value. A record keyed by an identity column has no id until its row is written, and Crystal has no date type without a clock. PostgreSQL's conflicts surfaced as raw errors, and a report needed a total, a join or every row at once (#133).

## Decision

1. **A schema is an immutable struct that declares its table once.** An instance is a stored row: it holds no connection and has no callbacks. Each table belongs to one schema.
2. **A record is keyed by a UUIDv7, or by an Int64 the database assigns as an opt-in.** PostgreSQL 18 is the floor for UUID-keyed tables, and Caramel checks no server version. A foreign key follows its target's key type, and the framework's bookkeeping tables stay bigint.
3. **The application mints the id, in the insert changeset.** SugarORM has its own UUIDv7 generator, whose ids strictly increase within a process, and the column keeps a database default for raw SQL. A client supplies an id only through a changeset that declares it.
4. **Every type outside the built-in set is stored through a codec, as text.** A codec opts into range queries with the constant `ORDERABLE`, and a `jsonb` codec into containment with `CONTAINABLE`, as `SugarORM::JSONB(T)` does. The decimal codec sits behind a require of its own, and refuses a value PostgreSQL would round.
5. **A calendar day is a `SugarORM::Date` in a `date` column.** It has no time of day and no zone.
6. **A text column declared as a date is retyped behind a check; every other type change halts.**
7. **Indexes and constraints are declared in the schema and named by SugarORM.** An expression check is compared by its name only. An index or foreign-key name over 63 bytes is cut and ends in a hash of the whole name, at compile time and at run time alike.
8. **A version field refuses a stale update.**
9. **A record's JSON holds only the columns its schema lists.** A schema that lists none fails compilation where a record would be written as JSON.
10. **A changeset is a class, and the only mutable boundary.** Its params are checked against the schema at compile time, and it carries the errors and the outcome of a write. An upsert is declared on it. A save that writes a `belongs_to` param turns a violation of that key into `does not exist` on the param; `foreign_key_constraint` rewords it, for a `belongs_to` param only.
11. **The facade builds a changeset and returns it.** Every facade method and query terminal also takes an explicit database handle.
12. **An association that was not preloaded has no methods.** Its accessor returns a generated sentinel type whose name carries the remedy, and a preload changes the query's return type. A `has_many` or `has_one` preload takes a query of its children, whose conditions and orders join the preload's one statement; it takes no limit.
13. **Queries are immutable and check names and types at compile time.** A value that may be nil does not compile in `where`; the literal `nil` is IS NULL. The top-level words `not`, `over`, `under`, `starting_with`, `ending_with` and `containing` are values keyword `where` takes; `not` keeps the rows with no value unless it says `unknown: :drop`. `containing(document)` on a `CONTAINABLE` codec column is `@>`, and `index :payload, gin: true` builds the GIN index that serves it; a path into the document stays in `where_condition`. `where_condition` is a method of its own. A lock names its strength and its wait: `lock(:no_key_update, wait: :skip_locked)`. `a.or(b)` keeps the rows either query matches, with `b` bringing only its conditions.
14. **The Repo holds one pool and binds connections to fibers.** A nested transaction is a savepoint. A transaction names its isolation level and read-only mode when it opens, and a savepoint keeps its transaction's level.
15. **Hand-written SQL is read as named tuples of a declared shape.**
16. **PostgreSQL's conflicts raise typed errors, and retrying a transaction is opt-in and outermost.** The outermost commit's error is typed too. A lock that is not free under `NOWAIT` or a `lock_timeout` raises `LockNotAvailable`, which is not a conflict and is not retried. A retry runs with no pause. A generated Destroy answers 409 when other rows still reference its record.
17. **Aggregates return PostgreSQL's exact text.**
18. **Joins go through `belongs_to` only.** `where(<belongs_to>: parent_query)` narrows by a parent query without a join, and `not(parent_query)` leaves its rows out. Either way the parent query brings its own conditions and tenant. `where(<has_many or has_one>: child_query)` keeps the rows with a child the query matches, and `not(child_query)` the rows with none; that is an `EXISTS`, not a join, and the child query brings its own conditions and tenant too.
19. **Batches and pages read by primary key.** The cursor is the last row's key, typed, with no encoding.
20. **`rest` is a query's complement.** Its conditions become one `IS NOT TRUE`, so the rows a query matches and the rows its `rest` matches are every row; it refuses joins, a limit and an offset.
21. **A band names a range of a numeric field once.** `band copies, scarce: 1..3, plenty: 4..` makes an enum keyword `where` takes; bands of one field may not overlap.
22. **`Repo.insert_all` writes many insert changesets of one class in one statement per set of columns.** Each is validated as an insert is, none is written when one is invalid, and each column travels as one array through `unnest`.
23. **An enum field stores each member as a word in text, behind a check that lists the words.** The word is the member's name in snake_case unless `words:` pins another; the check's name ends in a digest of the words, so a changed list replaces it; a `@[Flags]` enum and a default fail compilation.
24. **`update_all` sets fields on every row a query matches in one statement.** Its keywords are the columns other than the key, the tenant column, the version and the timestamps, checked at compile time. It counts the version up and sets `updated_at`, runs no changeset, and refuses a lock, a limit, an offset, an order and joins.

## Reasons

- Generated overloads, enums and sentinel types put every contract in the type system, so misuse fails at compile time, at the caller's line, with the remedy in the type's name. Crystal's `{% raise %}` and `method_missing` report at the outermost top-level expression instead.
- Changesets as classes keep the `def validate(cs)` cadence and leave schemas pure values.
- A `belongs_to` param maps its key's violation unasked, as a changeset already enforces NOT NULL and the kept key: the schema states the reference, and a missing or other tenant's row is the user's mistake, not the server's. Only a save that writes the key maps it, so other saves take no savepoint. The violation is matched by the key's exact name, which the schema and the changeset build alike. Rejected: opting in per key in `validate(cs)`, which left every custom changeset answering 500 where the default one answered with a field error; and matching by the key's columns, which a composite tenanted key does not name alone.
- Explicit handles and fiber binding let tests and jobs share one transaction without global state leaking between fibers.
- An id held before the insert lets one step name a record in events, jobs, URLs and child rows without a round trip. Sequential ids also tell anyone who sees one how many records exist.
- UUIDv7 leads with time, so new keys land at the right of a B-tree index and order by creation.
- Rejected: the stdlib `UUID.v7`. It has no counter, so two ids minted in one millisecond order at random.
- Rejected: the database alone mints the id. The application would again wait for `RETURNING` to learn the key.
- Rejected: a version check for PostgreSQL 18. The first migration that creates a UUID-keyed table already fails on an older server.
- Rejected: taking an id from any changeset. A client could pick or overwrite keys; one declared param makes the choice visible.
- Text means no codec value passes through a float. GMP is a link-time dependency, so a program that stores no `BigDecimal` does not link it.
- Ranges are opt-in because a text column compares by the database's collation, not as its values do.
- Containment is the one jsonb question an index answers in full and a document literal states in Crystal's own types: `containing({kind: "refund"})` is a NamedTuple, a Hash, an Array or a `JSON::Any`, sent as JSON in one bind. A record is refused, because its JSON holds every field, defaults included, and would match on keys the caller never named. The word is `containing` because it keeps the rows that hold the document, as it keeps the text that holds a string. The GIN index uses `jsonb_path_ops`, which is smaller and faster for `@>`; it does not serve the key operators `?`, `?|` and `?&`, so a raw `where("payload ? ?", key)` reads every row. It holds no tenant column, because GIN takes no uuid or bigint without `btree_gin`: in a tenanted schema PostgreSQL reads the tenant's own index and the GIN index together, or the tenant's rows alone, as their costs decide. Rejected: path conditions (`->>`, `@?`), whose paths are strings no compiler checks, so `where_condition` says them as plainly; and a GIN index on other types, which needs extensions or operators SugarORM does not write.
- A `Time` carries a zone, so a day read in one zone and written in another moves by one. Rejected: a `Time` field with a date codec, which hides the zone.
- The retype's check runs in the migration because `frappe db diff` sees a development branch, not the rows a deploy meets. Rejected: no check, which stops at the first bad value. Rejected: halting, which sends every application through add, backfill and drop.
- PostgreSQL rewrites the SQL of an expression check, so only its name can be compared.
- A `json` line makes each exposed column a decision; encoding every field leaks the ones added later.
- A lookup by a token must not match the rows whose token is NULL when the value happens to be nil.
- `where_condition` is its own method because another `where` overload turns "no parameter named" into "no overload matches".
- A conflict is a condition an application answers, with a 409 or a retry. A raw driver error makes every caller match SQLSTATE strings.
- PostgreSQL takes `SET TRANSACTION ISOLATION LEVEL` only before a transaction's first query and never in a savepoint, so the level is an argument of the call that opens the transaction, where a later edit cannot slip a read in front of it. Rejected: running a savepoint at the transaction's level silently when the caller asked for another.
- Rejected: retrying by default, which repeats work the author never marked as safe. A retry is outermost because PostgreSQL rolled the whole transaction back.
- Rejected: sleeping between retries. A fixed pause is a guess.
- Rejected: typed sums. The type of a PostgreSQL sum depends on the column's, and only the caller knows which value to build.
- Rejected: an opaque page cursor. Encoding adds a format to version and tamper-proof.
- The words are top-level methods, as `puts` is, so a query reads the same in an action, a spec or a script; a class's own method of the same name wins inside that class.
- `not` keeps the rows with no value by default, as `IS DISTINCT FROM` does; SQL's `<>` drops them without saying so.
- Rejected: operator hashes (`{not: …}`), which accept their keys in any order, and block predicates (`where { copies > 3 }`), where Crystal cannot refuse `&&` or `||` between two conditions, so half of one is dropped silently.
- A limit in a preload's query would count every owner's children together, so it is refused; a limit per owner needs a window function and is left for later. A `belongs_to` preload takes no query, because a filtered parent would make a required reference nil.
- A child keyword reuses `where` and `not` as the parent keyword does, so one word says "has" and "lacks" in both directions. The EXISTS names the child's table, so a child query that narrows by its own children nests to any depth; only a child of the owner's own schema takes an alias, one no nested condition uses, so the outer row keeps its name. A child query brings only its conditions, so one with preloads fails compilation, or raises inside `not`, whose type no longer holds them. Rejected: `where_any` and `where_none`, two more methods for what keyword `where` already says.
- The lock's strength and wait are Symbols checked when the query is built, as an `order_by` direction is: Crystal reports an unknown symbol on the wrong argument when two of them autocast to enums. `FOR NO KEY UPDATE` lets a child insert's foreign-key check run, which takes `FOR KEY SHARE` on the parent; `SKIP LOCKED` lets workers that claim rows each get another.
- `or` takes a whole query, so each half is written with the typed keyword `where`, and a query of another schema or one with preloads fails compilation. The tenant's condition stays outside the OR. Rejected: `or_where`, whose groups depend on the order of the calls around it.
- A word survives reordering the members, where a number does not, reads plainly in SQL and keeps the form of SweetTalk's closed sets ([ADR 0040](sweettalk/0040-values.md)): words written once, stored as text and checked by PostgreSQL. A pinned word lets a member be renamed without rewriting its rows. Rejected: a PostgreSQL enum type, which needs its own migrations and cannot drop a value; the member's Crystal spelling, which would tie stored rows to every rename; a check in Crystal alone, which leaves raw SQL unchecked. The derived check's name carries the words because an expression check is compared by name only. Removing a member rows still hold stops the migration at the check's validation: the differ reads the catalog, not the rows, and the new check already refuses that member in new rows.
- Rejected: keeping `where_null` and `where_in`; `where(field: nil)` and `where(<belongs_to>: parent)` say the same in the one `where`.
- `IS NOT TRUE` keeps the rows where a condition is NULL; `NOT` would leave them out of both halves.
- A range named once cannot drift between the queries that use it; an overlap would put one value in two bands.
- `unnest` keeps one SQL text for any number of rows, so one prepared statement serves every batch, and no batch reaches PostgreSQL's limit of 65,535 binds.
- A constraint a statement breaks cannot name its row, so `insert_all` raises it instead of marking a changeset.
- A bulk change that loads each row costs one statement per row, and raw SQL leaves out the tenant's condition a query adds. `update_all` validates nothing because a changeset validates one record's change; the database's constraints still hold, and a changeset loaded before the update sees the version moved. Rejected: a limit on `update_all`, which changes rows in an order the caller did not choose; and dropping an `order_by` without a word, since PostgreSQL's UPDATE has no order and a caller who wrote one may count on it.
