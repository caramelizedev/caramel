# Changelog

Caramel follows semantic versioning. During 0.x a minor release may break compatibility and a patch release never does ([ADR 0016](docs/decisions/0016-versioning-and-releases.md)). Write upgrade notes for the next release under Unreleased as bullets, with no heading of their own; `scripts/release` moves them into its section.

## Unreleased

- **Breaking:** an application installs the `caramel` shard from the repository each release is published to, `caramelizedev/caramel-shard`, which holds only what an application compiles against: `lib/caramel` no longer holds the framework's scripts, templates, tools, specs or website. After upgrading, run `frappe doctor`. Its new check, `Caramel shard source`, prints the `caramel` entry to write under `dependencies:` in `shard.yml` and the one to write under `shards:` in `shard.lock`, which pins the release's published commit. Replace both entries, then run `frappe setup`. An application that keeps the old entries still installs the whole repository into `lib/caramel`, and cannot add `sweettalk`, which names the published shard. `frappe new` writes the new entries ([ADR 0016](docs/decisions/0016-versioning-and-releases.md)).
- Frappé: `frappe shards [ARGS...]` runs the release's pinned Shards in the application, with the arguments as given, and exits with its status. Use it where you ran `lib/caramel/scripts/shards`, which the published shard does not hold. To add or change a dependency, edit `shard.yml`, run `frappe shards install`, which locks and installs it, then `frappe setup`. When `shard.lock` lacks a dependency that `shard.yml` names, `frappe setup` now stops before installing and names `frappe shards install` ([ADR 0013](docs/decisions/0013-frappe.md)).
- **Breaking:** SweetTalk is a shard of its own, `sweettalk`, and the `caramel` shard no longer holds it. An application with a domain first takes `caramel` from its published repository, as above. It then adds `sweettalk` to the `dependencies` of `shard.yml`, beside `caramel` and at its Caramel release's version, with the lines the SweetTalk guide shows under Opt in, and runs `frappe shards install`, which locks the shard, and `frappe setup`. An application that takes Caramel by `path:` also names that path for `caramel` in `shard.override.yml`.
- **Breaking:** the requires are the shard's. `require "caramel/sweet_talk"` becomes `require "sweettalk"`, and `caramel/sweet_talk/decimal`, `caramel/sweet_talk/money` and `caramel/sweet_talk/corretto` become `sweettalk/decimal`, `sweettalk/money` and `sweettalk/corretto`. `require "caramel"` stays above `require "sweettalk"`, and `require "caramel/corretto"` above `require "sweettalk/corretto"`, as a generated application has them; another order fails compilation and names the line to write first.
- **Breaking:** the commands are the shard's, with the same arguments and no alias: `frappe words`, `frappe glossary`, `frappe contexts`, `frappe requirements` and `frappe make domain` become `frappe sweettalk:words`, `frappe sweettalk:glossary`, `frappe sweettalk:contexts`, `frappe sweettalk:requirements` and `frappe sweettalk:make domain`. `frappe sweettalk:words` runs inside an application that locks the shard. The application binary's `glossary` and `requirements` become `sweettalk:glossary`, `sweettalk:contexts` and `sweettalk:requirements`, and print what Frappé printed. Frappé no longer keeps `.caramel/glossary.json`; delete it.
- Nothing is generated again: domain code, tables, channels and queued jobs are unchanged. An application's `AGENTS.md` and `.claude/skills/sweettalk/SKILL.md` still name the old commands and requires; edit them by hand, or replace the skill with the shard's, `lib/sweettalk/templates/SKILL.md`, which the next `frappe sweettalk:make domain` also writes where the file is absent.
- **Breaking:** Corretto: `Corretto.property(Owner.method)` runs any class method whose arguments each have a type, and names no library. A spec that runs it on a SweetTalk calculation now adds `require "sweettalk/corretto"` after the domain is required; without it the property fails compilation with `Corretto.property cannot draw …`. Corretto draws `Int32`, `Int64`, `Bool`, `String`, nil, unions, arrays and hashes; any other type draws itself with a class method `corretto_draw(random : Random) : self`. A case that raises `Corretto::Property::Skip`, or an exception named with `Corretto::Property.outside`, is skipped. `Corretto::Property::Run#calculation` is now `label`, and `Corretto::Property::Outcome` is removed ([ADR 0010](docs/decisions/0010-corretto.md), [ADR 0035](docs/decisions/sweettalk/0035-reads-and-rules.md)).
- **Breaking:** Crema: `Caramel::Crema.command` raises `ArgumentError` for a name that is already registered, where it replaced the earlier command. Give your command another name, or pass `replace: true` to take the name over, as the recorder does for `insights` ([ADR 0013](docs/decisions/0013-frappe.md)).
- **Breaking:** Frappé: `frappe make tenancy` no longer reads or writes `app/domain/`. In an application with a SweetTalk domain, add `tenant App::Account`, with your tenant model, to each domain module after its `include SweetTalk` line and before its contexts. Until you do, the application fails to compile with a message that names the module and the line. `frappe sweettalk:make domain` still writes the line in an application that is already multi-tenant ([ADR 0025](docs/decisions/0025-tenancy.md)).
- **Breaking:** SugarORM: `where_null` and `where_in` are removed, with no deprecation release. Write `where(field: nil)` for `where_null(:field)`, and `where(<belongs_to>: parent_query)` for `where_in(:<belongs_to>_id, parent_query)`: the keyword is the association's name, not its column. `Team.query.where_null(:billing_email)` becomes `Team.query.where(billing_email: nil)`, and `User.query.where_in(:team_id, teams)` becomes `User.query.where(team: teams)`. A `finds` block in SweetTalk may call `where`, `order_by`, `limit` and `offset` only; the error that refuses another call no longer lists `where_null`. The messages of the refusals `where_in` raised now say `where takes a parent query without joins`, and `narrow by a parent query, where(<belongs_to>: parent), instead of joins`. The `NULLABLE_WHERE` fix text `frappe check` prints now says `write where(x: nil)` ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- Frappé: a shard adds commands to Frappé, each run as `frappe SHARD:COMMAND`. In an application whose `shard.lock` locks the shard and whose `lib/` holds it, `frappe help` lists a group for the shard, `frappe help SHARD` lists its commands, `frappe agent-manifest` prints each in full and the completion script completes them. A manifest Frappé refuses is reported with its file, the rule and a remedy, and stops no other command. Nothing to do unless you write a shard ([ADR 0013](docs/decisions/0013-frappe.md)).
- Frappé, for shard authors: declare the commands in `frappe.yml` at the shard's root: `format: 1`, each command's `syntax` without the shard's name, `brief`, `description`, `examples` and `run`, and under `families` the line for leading words that longer commands share. A command with `run: application` is one your code registers with `Caramel::Crema.command("SHARD:COMMAND", …)`; Frappé runs it in the development build with the application's `.env` and `CARAMEL_ENV=development`, prints its output as it is written and passes standard input on, and the application must require the shard. A command with `run: tool` runs in the program whose Crystal entry file under `src/` the manifest names with `tool:`; Frappé builds it once for each version of the shard, reuses the build in every project, and runs it in the project's root, so it works before the application requires the shard. The program requires `caramel/frappe/toolkit`, the `Caramel::Frappe::Toolkit` that Frappé's own generators use, and reads `CARAMEL_PROJECT_ROOT`, `CARAMEL_DIAGNOSTICS` and `NO_COLOR`.
- Frappé: `frappe completion zsh|bash|fish` prints a script that asks Frappé each time the shell completes, so a project's shard commands complete. Print and load the script once more; no later release needs a new one. In bash, load it with `eval "$(frappe completion bash)"`: `source <(frappe completion bash)` defines nothing in the bash 3.2 that macOS ships. In fish, a candidate matches when it begins with what you typed.
- The application binary has two new commands: `APP commands` prints the name of each command it registers, and `APP spec-ids` prints the ids a full spec run must name. A library declares such ids with `Caramel::SpecIds.declare`, and SweetTalk declares its requirement ids there. `frappe corretto` checks the same ids as before; its failure now reads `No example names AC-13: …`, where it read `No example names requirement AC-13: …` ([ADR 0010](docs/decisions/0010-corretto.md)).
- Frappé: a new application's `.ameba.yml` no longer excludes `app/domain/**` from `Lint/UnusedArgument`, and its `AGENTS.md` no longer has the `Domain:` and `Domain rules:` lines. `frappe sweettalk:make domain` adds both when it makes the first domain, and refuses with the lines to add by hand when it cannot edit a file. An existing application keeps what it has and needs no edit.
- Frappé: a change under the `src/` of any shard that the application depends on by path rebuilds the application at the next command; before, only the framework's source did. `frappe dev` does not watch those files: save an application file, or restart it.
- Caramel now pins Crystal 1.22.3, which closes six security issues, four of them in HTTP parsing (whitespace before a header value, `Connection: close`, the chunk line and `Content-Length`), and rejects malformed Bcrypt hashes. Installing this release sets up a new toolchain directory, so its first builds start with an empty compiler cache. If you use the editor tools, run `frappe lsp install` again after installing. New applications declare `crystal: ">= 1.22.3"` in `shard.yml`, and `frappe build` compiles in `crystallang/crystal:1.22.3-alpine`.
- On macOS the toolchain's compiler is now Caramel's own build of that release, from [caramel-crystal](https://github.com/caramelizedev/caramel-crystal), because the official macOS compiler generates code on one thread ([ADR 0001](docs/decisions/0001-toolchain-and-setup.md)). Builds that compile many modules are faster: on an M3 Pro, a 22-resource application's first build went from 30 s to 12 s, a rebuild after an edit that reaches many modules from 14 s to 5 s, and a rebuild that reuses every object from 5 s to 4 s. The compiler's peak memory rises, from 3.2 GB to 4.5 GB on that first build. Development builds now link PCRE2 10.49, which the same archive carries, where they linked 10.42.
- Frappé: crystalline, as `frappe lsp install` builds it, now finds definitions in the standard library in its first session after it is installed. Before, that session answered nothing for go-to-definition into the standard library; later sessions were unaffected.
- SugarORM: keyword `where` takes the words `not(value)`, `over(value)`, `under(value)`, `starting_with(text)`, `ending_with(text)` and `containing(text)`, so a query can say `!=`, `NOT IN`, `IS NOT NULL`, `>`, `<` and `LIKE`: `Book.query.where(status: not("withdrawn"), copies: over(3), title: containing("tea", any_case: true))`. `not` takes a value, an Array, a Range, `nil` or a `Text` word; `over` and `under` take a column that accepts a range; the text words take a String column. The words are top-level methods, as `puts` is, so no `include` is needed; a class's own method of the same name wins inside that class, so a class that defines `not`, `over`, `under`, `starting_with`, `ending_with` or `containing` reads its own. A word on a codec column fails compilation. An `Int32` literal inside a word widens on an `Int64` or `Float64` column, so `where(id: not(3))` compiles; a foreign key still needs `3_i64`. `not(…)` keeps the rows with no value in a nullable column, as `IS DISTINCT FROM` does; write `unknown: :drop` to leave them out, as `<>` does. A value that may be nil inside `not` does not compile, as it does not outside it, and the message says to write `not(nil)`. Text matches the words literally: `%`, `_` and `\` in the text match themselves. A belongs_to takes its parent query, or `not(parent_query)` for the rows it leaves out: `Book.query.where(author: Author.query.where(archived: false))`; the parent query keeps its own conditions and tenant, and refuses joins ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SweetTalk: a `where:` of `finds`, `counts`, `sums`, `groups` and a specification takes the same words, with the same meaning in Crystal and in PostgreSQL: `specification Ungifted, on: Jar, where: {note: not("gift")}` holds for a jar with no note, and `not("gift", unknown: :drop)` does not. A word on a composite or a codec attribute is not supported ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `query.rest` is the rows a query leaves out. It replaces the query's conditions with `(…) IS NOT TRUE`, so the rows a query matches and the rows its `rest` matches are every row, NULLs included; a query with no conditions has an empty `rest`. It keeps the orders, the preloads and a lock, leaves a tenant's condition outside the complement, and raises `ArgumentError` for a query with joins, a limit or an offset ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `band seats, few: 1..3, many: 4..` in a schema block names ranges of an `Int32`, `Int64` or `Float64` field once. Keyword `where` takes a band's name for its range, `where(seats: :many)`; `Team.seats_band(2)` returns `Team::SeatsBand::Few`, or nil. A band of an unknown, non-numeric or codec field, a value that is not a range literal of the field's type, an empty range, a repeated name and two overlapping bands of one field fail compilation at the declaration. `not(:many)` does not compile ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `SugarORM::Repo.insert_all(changesets)` writes many insert changesets of one class in one statement for each set of columns they write, in one transaction (a savepoint inside an open one), and `Repo.insert_all(db, changesets)` takes a handle. Each changeset is validated as `Repo.insert` validates it; when one is invalid none is written, and `insert_all` returns false. Each saved changeset holds its record. The SQL text is the same for any number of rows, because each column is sent as one array through `unnest`, so no batch reaches PostgreSQL's limit of 65,535 binds. A changeset class that declares `upsert` upserts: two changesets of one key raise `ArgumentError`, and a row a `DO NOTHING` left alone is read in one more statement. A unique, check or foreign-key violation raises its `SugarORM::*Violation`, writes none and marks no changeset, as a statement cannot name its row. A changeset built from a record, or one that was already inserted, raises `ArgumentError`, and so does one that writes no column or an array column ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: a changeset that writes a `belongs_to` param turns a violation of that key into an error on the param, `does not exist`, the way it refuses a missing NOT NULL value: `Book.create(author_id: deleted_author_id)` returns an unsaved changeset with `does not exist` on `author_id`. A row of another tenant reads as missing. `cs.foreign_key_constraint(:author_id, "names no author")` in `validate(cs)` rewords the error; it takes only a `belongs_to` param of that changeset, and any other field fails compilation. The message is `errors.reference_missing` in a catalog. Only a save that sets the key takes the savepoint the mapping needs. Deleting a row others reference, `Repo.insert_all` and hand-written SQL still raise `SugarORM::ForeignKeyViolation`. **Breaking:** `create`, `update` and any changeset with a `belongs_to` param no longer raise `ForeignKeyViolation` for a missing row. A key name over 63 bytes is now cut and ends in a hash, as an index name is, so `frappe db diff` replaces such a key once ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `SugarORM::Repo.transaction(isolation: :serializable)` opens a transaction at that level, set before the block's first statement; `:repeatable_read` and `:read_committed` are the others, and without `isolation:` the transaction has the server's default, as before. `read_only: true` refuses writes, in the transaction or, from a nested call, only in its savepoint. A nested call that names a level other than its transaction's raises `ArgumentError`, because a savepoint keeps its transaction's level; a Corretto example runs in a savepoint of a READ COMMITTED transaction, so an example that opens a SERIALIZABLE transaction must be tagged `catalog`. Replace `SugarORM.sql_exec("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")` at the top of a block with `isolation: :serializable` ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- Caramel now requires crystal-pg 0.32.0, which closes result sets that a read leaves early and decodes PostgreSQL range columns. In an application, run `frappe shards update pg`, then `frappe setup`. Code that reads `PQ::ConnInfo#sslmode` gets a `PQ::SSLMode` where it got a Symbol.
- Latte now runs Caddy 2.11.9, with the bug and security fixes of its 2.11.5 to 2.11.9 releases, and CoreDNS 1.15.0. Installing this release sets up a new toolchain directory with the new CoreDNS; nothing else changes.
- `frappe new` writes htmx 4.0.2, with the fixes of its 4.0.1 and 4.0.2 releases. An existing application keeps its own copy under `public/assets/`; to take the new one, copy `vendor/htmx/htmx-4.0.2.min.js` from Caramel's repository to `public/assets/` and `app/assets/vendor/`, change the name in the layout's script tag, and delete the old file.
- SugarORM: `index` takes `where:`, a SQL condition, for a partial index, as in `index :email, unique: true, where: "deleted_at IS NULL"` for an address unique among live rows. Its name ends in `_where_` and a digest of the condition, so `frappe db diff` builds a new index when the condition changes and drops the old one afterwards. A partial unique index maps its violation to the field as any unique index does, and is no `upsert` target. A partial index needs a table name of at most 30 bytes, so its name keeps `index_<table>_on_` and `_where_<digest>` within 63, and a longer one fails compilation. Indexes over an expression, such as `lower(email)`, are still not declared ([ADR 0008](docs/decisions/0008-migrations.md)).
- The schema document an application prints for `frappe db diff` is version 5, which holds each index's `where:` and `gin:`. Frappé still reads versions 3 and 4, from an application's older `caramel` shard; an older Frappé stops at version 5 with `unsupported schema document version`, so upgrade Frappé first.
- SugarORM: `query.update_all(field: value, …)` sets fields on every row a query matches in one `UPDATE`, inside the bound tenant, and returns how many rows changed. Its keywords are checked at compile time; a key, the tenant column, the version and the timestamps are not among them. It counts the version up and sets `updated_at`, runs no changeset, and raises `ArgumentError` after `lock`, `limit`, `offset`, `order_by` or `joins` ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `preload(:books, Book.query.where(published: true).order_by(:published_at, :desc))` loads only the children the query keeps, in its order, in the preload's one statement; a `has_one` preload takes the first child in that order. The query must be of the association's schema with no preloads of its own, and only `has_many` and `has_one` take one, or the call fails compilation; a query with `limit`, `offset`, `joins` or `lock` raises `ArgumentError` ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: keyword `where` takes a `has_many` or `has_one` association with a query of its children: `Team.query.where(users: User.query.where(role: "admin"))` keeps the teams with an admin, and `where(users: not(User.query))` the teams with no users. Each is one `EXISTS` that carries the child query's conditions and its tenant, and a child query may narrow by its own children in turn. A child query with `limit`, `offset`, `joins` or `lock`, or with preloads inside `not`, raises `ArgumentError`; a query of another schema, or with preloads, fails compilation ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `lock` takes a strength and a wait: `lock(:no_key_update)`, `lock(:share)` and `lock(:key_share)` lock `FOR NO KEY UPDATE`, `FOR SHARE` and `FOR KEY SHARE`, and `lock(wait: :skip_locked)` and `lock(wait: :nowait)` add `SKIP LOCKED` and `NOWAIT`. `lock` alone is `FOR UPDATE`, as before. A lock that is not free under `NOWAIT` or a `lock_timeout` (SQLSTATE 55P03) raises `SugarORM::LockNotAvailable`, which `Repo.transaction(retries:)` does not retry ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `a.or(b)` keeps the rows either of two queries of one schema matches, written as one `(…) OR (…)` inside the bound tenant; a later `where` narrows both halves. `b` brings only its conditions, so it may not order, limit, join, lock or preload, and a query of another schema fails compilation ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: keyword `where` takes `containing(document)` on a `jsonb` field stored through `SugarORM::JSONB(T)`, PostgreSQL's `@>`: `Event.query.where(payload: containing({kind: "refund", tags: ["late"]}))` keeps the rows whose document holds every key with an equal value, and every element of an array, at any depth. The document is a NamedTuple, a Hash, an Array or a `JSON::Any`, sent as JSON in one bind; a record does not compile, since its JSON holds every field, defaults included, and would match on all of them. A row whose document is NULL matches no containment. `index :payload, gin: true` builds a GIN index with `jsonb_path_ops`, which serves `@>` and not the key operators `?`, `?|` and `?&`; it takes one such field and no `unique:`, and anything else fails compilation. In a tenanted schema it holds no tenant column, and PostgreSQL reads it beside the tenant's own index. `frappe db diff` builds it online, and replaces a btree index of the same name with it through the swap name. A path condition, such as `payload->>'kind'`, stays in `where("…", value)`. A codec of your own opts in with `CONTAINABLE = true` when its column is `jsonb` ([ADR 0007](docs/decisions/0007-sugarorm.md), [ADR 0008](docs/decisions/0008-migrations.md)).
- SugarORM: on a field stored through `SugarORM::JSONB(T)` with `T` a `JSON::Serializable` record, `containing({…})` checks the NamedTuple's keys against `T`'s JSON keys, a `@[JSON::Field(key:)]` included, and each value's JSON kind against the field's: `containing({knd: "refund"})` and `containing({retries: "two"})` fail compilation at the caller's line, naming `T`'s keys or the kind it takes, and `frappe check` reports them as `DOCUMENT_SHAPE`. A number of any width matches a number, and nested objects, a Hash and a `JSON::Any` are not checked. `not(containing(document))` keeps the rows whose document does not contain it, and those whose document is NULL unless `unknown: :drop` ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `page(20, by: :created_at)` pages in the order of a field, then the primary key, ascending or `direction: :desc`: `feed = Post.query.page(20, by: :created_at, direction: :desc)` and `Post.query.page(20, by: :created_at, after: feed.after, direction: :desc)`. The cursor in `after` is the last row's field and key, `{Time, Post::PrimaryKey}`, typed and with no encoding, so an action that passes it in a URL carries both values. `by:` takes a field that is never nil and is not the key: a `String`, `Int32`, `Int64`, `Float64`, `UUID` or `Time` field, a `belongs_to` key, `created_at` or `updated_at`, or a codec field whose codec is `ORDERABLE`; any other, and a cursor of the wrong types, fails compilation and lists the fields `page` takes. Rows that tie on the field follow the key, so none is skipped or repeated, and a deleted cursor row skips nothing. For a large table, index the field and the key together, `index :created_at, :id`, with the tenant column first in a tenanted schema, `index :account_id, :created_at, :id`. PostgreSQL keeps a `Time` to the microsecond, so write a cursor's `Time` into a URL with `to_rfc3339(fraction_digits: 6)`; with whole seconds the next page repeats or skips rows. A page loads its preloads for the rows it returns only. `page` without `by:` is unchanged ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: a page goes back as well as forward: `page(20, before: page.before)` reads the rows just before the cursor, in the page's order, with `by:` or without, and `before` is the cursor of the page before, nil on the first. `SugarORM::Page` is `Enumerable` over its records and has `size`, `empty?`, `more?` and `earlier?`. `page.after_params` and `page.before_params` write its cursors as query parameters, `{"after" => "2026-05-01T12:00:00.123456Z", "after_key" => "42"}`, with a `Time` to the microsecond. A page given both `after:` and `before:` raises `ArgumentError` ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- Contracts: `cursor after : {Time, Int64}` in a contract binds `after` and `after_key`, as `page.after_params` writes them; `contract.after` is the pair, or nil when neither is given, and one without the other answers 422 with `is required` on the missing one ([ADR 0003](docs/decisions/0003-routing-and-ingress.md)).
- Frappé: `frappe check` warns `PAGE_INDEX` at each `page(by: :field)` that no index serves: no index starts with the field and the key, or with the tenant column, the field and the key in a tenanted schema, and no unique index holds the field alone. The warning names the `index` line to add, and the check still passes. MRDP prints it as a `WARN` line. The check compiles with `-D caramel_check`, which turns the warnings on ([ADR 0013](docs/decisions/0013-frappe.md)).
- Frappé: `frappe check` warns `CONTAINS_INDEX` at each `where` that passes `containing(…)` or `not(containing(…))` to a field that no GIN index holds, and names the `index :field, gin: true` line to add; a partial GIN index does not count. The check still passes ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: a field may be a Crystal `enum`, as in `field status : OrderStatus`. Each member is stored as a word in a `text` column: its name in snake_case (`OnHold` as `on_hold`), or the word `words: {on_hold: "held"}` pins, so a renamed member can keep its rows. The schema derives a check that the column holds one of the words, so a hand-written codec and `check :status, "status IN (…)"` can go. The check's name ends in a digest of the words, so adding, removing or pinning one makes `frappe db diff` replace it; a migration that removes a member rows still hold stops while validating the new check and names it. A `@[Flags]` enum, a default, a pin of an unknown member, a word that is not letters, digits and underscores, and two members with one word fail compilation ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- **Breaking:** Latte now runs PostgreSQL 19 for development. In each application, change `postgresql_major: 18` to `postgresql_major: 19` in `config/environment.yml`; until you do, Frappé stops with a message that names the line. Production needs no change: Caramel still works with PostgreSQL 18 or newer there.
- Latte upgrades its PostgreSQL 18 cluster to 19 the first time it starts after you install this release, with `pg_upgrade`, which copies the data and leaves the 18 cluster as it was ([ADR 0016](docs/decisions/0016-versioning-and-releases.md)). The first start takes longer while it copies. The upgrade's output is in `logs/postgres-upgrade.log` under Caramel's state directory. If the upgrade fails, Latte names the log, keeps the 18 cluster and tries again at the next start. Once your applications run, you can delete `services/postgres/18` under the state directory; Latte never deletes it.
- The toolchain now carries PostgreSQL 19.0, with PostgreSQL 18.7 beside it for that upgrade, and installs with mise 2026.12.7. Installing this release sets up a new toolchain directory.

## 0.23.0 - 2026-11-08

### Upgrade notes

- Frappé: `frappe help` prints the commands in groups, from getting started to shipping, one short line for each command or family of subcommands, then examples and where to learn more. `frappe help WORDS` and `frappe WORDS --help` print one command's description, usage and examples, or list a family's subcommands (`frappe help db branch`); a family run without a subcommand, such as `frappe db`, lists its subcommands on a terminal and exits 1. A usage error on a terminal ends with `Run frappe COMMAND --help for details.`, or with the family's commands. The commands that change state end with one aligned `Next:` block. `NO_COLOR` and `TERM=dumb` turn colour off. `frappe completion zsh|bash|fish` prints a completion script for commands, subcommands, options and their choices. Output when stdout is not a terminal and every MRDP block keep their format, and `frappe agent-manifest` keeps its format with the new `help [COMMAND...]` and `completion` lines ([ADR 0013](docs/decisions/0013-frappe.md)). A script that read an old one-line hint (`Run frappe migrate to apply the new schema.`, `Next: run frappe migrate and open /PLURAL/new.`) reads the `Next:` block instead.
- Frappé: `frappe words [WORD] [--json]` prints SweetTalk's vocabulary without an application: every word with its kind and a one-line summary, or one word's usage, each option with the forms it takes, its default and what it does, an example that compiles and its guide section. An unknown word exits 1 naming the nearest. It reads the doc comments and parameters of the macros of the release you run, so it cannot name an option a macro lacks, and `scripts/check` fails when a macro has no entry, an example does not compile, or the guide or the skill writes an option no word takes ([ADR 0013](docs/decisions/0013-frappe.md)).
- SweetTalk: the skill `frappe make domain` writes no longer says never to add up with `SugarORM.sql`. It says to prefer `sums` and `groups`, and to use `SugarORM.sql` only for what they cannot state, such as an average, a `Float64` or `Time` key or several keys, with the tenant predicate written out ([ADR 0035](docs/decisions/sweettalk/0035-reads-and-rules.md)). Refresh an application's copy with `cp lib/caramel/templates/skills/sweettalk/SKILL.md .claude/skills/sweettalk/`.
- SugarORM: `field id : UUID, primary: true` is a `uuid` key with the default `uuidv7()`, minted by the insert changeset when it is built (`changeset.id`); a UUID-keyed table needs PostgreSQL 18. `field id : Int64, primary: true` keeps its identity column, so existing schemas change nothing ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- Frappé: `frappe make resource` and `frappe make tenancy` now write UUID keys; pass `--int64` to keep the Int64 identity key of earlier releases ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SweetTalk: a domain without a tenant now keys its aggregates and entities by UUID. Add `ids Int64` on the line after `include SweetTalk` to keep existing tables; without it `frappe db diff` halts on the changed key. A domain with a tenant follows the tenant's key type ([ADR 0033](docs/decisions/sweettalk/0033-framework-boundary.md)). The skill `frappe make domain` writes says so; refresh an application's copy with `cp lib/caramel/templates/skills/sweettalk/SKILL.md .claude/skills/sweettalk/`.
- SugarORM: `SugarORM::Page(R)` is now `SugarORM::Page(R, K)`, `K` the schema's `PrimaryKey`; update code that names the type ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SugarORM: `param id` on a changeset of an Int64-keyed schema fails compilation; a UUID key takes `param id : UUID`, the only way a client supplies an id. An update that changes the id adds `cannot be changed` (`errors.key_kept`) ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- Tenancy: a UUID tenant's cache and channel prefix is `t` + 25 base-36 characters + `:`, and its event channels hold at most 36 characters; an Int64 tenant keeps `t<digits>:` and 42 ([ADR 0025](docs/decisions/0025-tenancy.md)).
- SweetTalk: `within Picking do … end` continues context Picking, declared before it in the same domain module, in another file. It takes the words a context's body takes and no option, and every check reads every block: the context map joins their text, queries are checked once the program's top level is complete, and the event log and a `once_by:` unit work from any block. A `within` of no earlier context, of a kernel or inside a context, a `publishes` in two blocks of one context, and two borders with one context or outside system fail compilation. The guide's "Split a context across files" gives each context a directory and each aggregate a file; the skill `frappe make domain` writes says so, so refresh an application's copy with `cp lib/caramel/templates/skills/sweettalk/SKILL.md .claude/skills/sweettalk/` ([ADR 0030](docs/decisions/sweettalk/0030-scope-and-modules.md)).
- SweetTalk: in `SweetTalk.preview`, a unit's `never` and `always` lines no longer end the run. Each that fails adds its sentence to the new `preview.blockers`, in the order they ran, and the preview keeps the run's events and changes; `preview.refusal` is the first blocker, so a screen that hides its confirm button on `refusal` still does. Once the run holds a blocker, a line whose block raises is skipped. A commit and a plain call still refuse with the first line that fails, and a preview with no failing line keeps its fingerprint. `SweetTalk.preview` now answers a `SweetTalk::Preview::Of(T)`, a `Preview` whose `value` is what the block returned, nil when the body was refused, and `to_json` adds `blockers` ([ADR 0046](docs/decisions/sweettalk/0046-transactions.md)). The skill `frappe make domain` writes says a screen that refreshes as a person types loads with `find` and calls a calculation instead of previewing; refresh an application's copy with `cp lib/caramel/templates/skills/sweettalk/SKILL.md .claude/skills/sweettalk/`.
- SweetTalk: a `sums` or `groups` that adds up an entity's attribute takes conditions on each entity in `where:`, under the name of its list, as in `where: {member: member, state: :placed, lines: {tea: teas}}`, and `groups …, of: Line.price, by: :id` answers one total per aggregate, in id order; neither joins. `sums` of a `Money::Amount` answers `Hash(Currency, Amount)`, one total per currency in code order, in one statement; a `Minor(USD)` adds up as a number, and `groups` with `by:` an amount groups by its currency. A `groups` that adds up an `Amount`, and a `sums` or `groups` that filters a list of entities it does not add up, fail compilation ([ADR 0035](docs/decisions/sweettalk/0035-reads-and-rules.md), [ADR 0063](docs/decisions/sweettalk/0063-money.md)). Existing queries are unchanged. The skill `frappe make domain` writes says so; refresh an application's copy with `cp lib/caramel/templates/skills/sweettalk/SKILL.md .claude/skills/sweettalk/`.

### Breaking changes

- **sugar_orm:** key records by a UUIDv7 the application mints, with Int64 as an opt-in (5e54ff4)

### Features

- **frappe:** frappe words prints a SweetTalk word's options (c851910)
- **frappe:** redesign help, usage errors, next steps, colour and completion (791e75e)
- **sweet_talk:** continue a context in another file with within (2e72d56)
- **sweet_talk:** list a unit's failing lines as preview blockers and answer the block's value (ad05c0c)
- **sweet_talk:** filter an entity's rows, total per aggregate and add up amounts in sums and groups (71cd621)

## 0.22.0 - 2026-11-07

### Upgrade notes

- SweetTalk: `Billing.logged(…, before: moment)` reads a context's event log as it stood at a moment, on the typed, all-classes and `subject:` forms: the events whose `occurred_at` is earlier than `moment`, the bound left out, beside `since:`, which keeps it. It reads when an event was emitted, so what was known then; a log kept a number of days answers with what remains. The SweetTalk guide's "Read what was known at a time" shows the pattern for corrections: keep the result in effect on the aggregate, set by the command that finalises the correction, and read what was known before it from the log. Nothing changes for an application that does not pass `before:` ([ADR 0041](docs/decisions/sweettalk/0041-events.md)).
- SweetTalk: a value with `one_of:` also writes `enum Kind::Member`, one member per word in the listed order (`net_settlement` is `NetSettlement`), with `kind.member` and `Kind.new(member)` (or `Kind.new(:receipt)`) between the two; the column, its CHECK and the check's hash are unchanged, so nothing migrates. Write a branch over a kind as `case kind.member in .receipt? … end`, with no `else`: a member added to the list then fails compilation at every `case` that misses it, naming the member, where a `when … else` sent it to the default arm ([ADR 0040](docs/decisions/sweettalk/0040-values.md)).
- SweetTalk: `moves` also writes `Order.moves_from(state)`, the states a mover may enter from `state` in the order `moves` first names them, and `order.may_become?(state)`; the movers stay private. A screen that offered commands by comparing `state` text can map each state of `moves_from(order.state)` to its command in a `case … in`, which fails compilation when a state is added.
- SweetTalk: `refuse "…", on: :tins`, and `on:` on `never`, `always` and a unit's rules, name the field a refusal is about (`refusal.on`, `"tins"`; a service raises `SweetTalk::Refusal.new("…", on: :tins)`). An action answers it under that field when its contract declares it, through the new `contract.field?(name)` (and `Contract.field?(name)`), and under `_base` otherwise, so a refusal without `on:` answers as before; an application that mapped refusal sentences to fields can name the field at the `refuse` instead. An `on:` that is not a symbol fails compilation.
- SweetTalk: `SweetTalk.preview { … }` runs a body dry, with the commit's locks, in a transaction that always rolls back, and answers a `SweetTalk::Preview` (`events`, `changes` before and after, `warnings`, `refusal`, `summary`, `fingerprint`, `to_json`); `SweetTalk.commit(expected) { … }` runs the same body, compares its fingerprint before the transaction ends and raises `SweetTalk::Stale`, a refusal carrying the fresh preview, when the world moved, writing nothing ([ADR 0046](docs/decisions/sweettalk/0046-transactions.md)). `SweetTalk::Fingerprint` is a contract field value for the hidden field a form carries, and an unrescued `Stale` answers 422 through `render_stale(contract, stale)`, a JSON client getting the fresh preview under `preview`. A hand-kept preview path with its own hash can be replaced by the real body inside `preview` and `commit`. A unit's `warn "…" { … }` line refuses a plain call with its sentence and is confirmed by a fingerprint that holds it. A command, a factory or a unit body that names an `outside:` border's module no longer compiles: move the call into a `whenever` on the command's event, or before the change. `Caramel::Outbound` raises `Caramel::Outbound::Refused` while a preview runs. The aggregate, entity and event macros now define `__sweettalk_canon`, and `moves` defines `SWEETTALK_FINAL`, the states no move leaves.
- SweetTalk: `calculation share(total : Cents, parts : Int32), returns: Array(Cents), means: "…" do … end` in a context declares a typed function, `Billing.share`, with no transaction, repository, event or command, listed in the glossary with kind `calculation` and in `SweetTalk.calculations`, and nameable in `publishes`. A `never` or `always` line in its body is a rule on `result`; a broken one raises the new `SweetTalk::Broken`, a defect that rolls back its transaction and answers 500, not a refusal. A calculation whose body or rules reach `SugarORM`, `Repo`, `Rows`, `SweetTalk.lock`, an aggregate's class, `emit`, a service or a unit, or that takes or returns an aggregate, fails compilation. Nothing changes for an application that declares none, except that the `publishes` refusals now name "services, units and calculations" ([ADR 0035](docs/decisions/sweettalk/0035-reads-and-rules.md)). [ADR 0030](docs/decisions/sweettalk/0030-scope-and-modules.md) states when a SweetTalk word gets a require of its own, as `caramel/sweet_talk/decimal` has.
- Corretto: `Corretto.property(Billing.share)` runs a SweetTalk calculation on 200 cases drawn from its argument types (bounds, `one_of:` members, decimal scale, days, parts, arrays of at most 8), outside a session and without a database; a case the calculation refuses is skipped, and a broken rule fails the example with the case, its arguments and `rerun with CORRETTO_SEED=N`. `frappe corretto` passes `CORRETTO_SEED` from the shell to its workers, the one shell setting they receive ([ADR 0010](docs/decisions/0010-corretto.md)). Nothing changes for existing specs.
- SweetTalk: `require "caramel/sweet_talk/money"` (which requires `caramel/sweet_talk/decimal`) adds money words to a context or a kernel ([ADR 0063](docs/decisions/sweettalk/0063-money.md)). `currencies %w[USD EUR JPY], means: "…"` declares `Currency`, a closed set checked by PostgreSQL, with each code's minor units from ISO 4217 list one (2026-09-17) and `exponent: {XAU: 4}` for a code the list lacks or marks N.A.; `Minor(Currency::USD)` counts minor units and adds only its own currency, so `Minor(USD) + Minor(EUR)` and two `Amount`s added fail compilation, and `Money.same(a, b) { |x, y| x + y }` and `Money.by_currency` combine amounts whose currency is data. `has original : Money::Amount` stores `original_currency` and `original` (bigint); `Minor(USD).parse("12.345")` refuses and `round(text, rounding:)` rounds on purpose; `quote Rate, rounding: :half_up` keeps a dated rate as an exact fraction that `amount.convert(rate)` applies, with exact `inverse` and `through`. Nothing changes for a domain that does not require the module; one that stores money as a `Currency` and a `Cents` value side by side may move to `Money::Amount` and run `frappe db diff`, then `frappe migrate`, for its new columns and checks.
- SweetTalk: `allocation split, of: Money::Amount, by: Weight, remainder: :largest_fraction, means: "…"`, after `require "caramel/sweet_talk/money"`, declares the calculation `split(total, weights)` that shares an amount among the keys of a `Hash` (`Int64`, or the type `per:` names) in proportion to their weights, exactly: each key gets the floor of its share, and the units left go one each to the largest fractions, ties to the smaller key, or all to the first or last key with a weight (`:first`, `:last`) or to a key passed as a third argument (`:to`). Its rules on `result` say the parts add up to the total, each is the floor or ceiling of its share and a zero weight gets nothing, and `Corretto.property` now draws hashes and amounts to run them; a negative weight or weights summing to zero refuse, and `Float64`, `to_f` or a float literal in its types or block fails compilation ([ADR 0063](docs/decisions/sweettalk/0063-money.md)).
- SweetTalk: a `follows: Catalogue` in a context whose text names no `Catalogue::` and calls no `Catalogue.verb` outside `border Catalogue`, and a `shares: Money` in a context or kernel that names nothing in Money, no longer compile; the error names the edge at the context's line ([ADR 0036](docs/decisions/sweettalk/0036-strategic-design.md)). Remove each edge it names: `Catalogue` from `follows:`, or `Money` from `shares:` and the sharer from Money's `shared_by:`. An unused edge used to count in the cycle check.
- SweetTalk: `SweetTalk.report` returns every glossary term with the facts its declaration holds (a value's bounds and `one_of:` words, an aggregate's states and moves, an event's handlers in run order, a unit's `changes:` and `locks:`, a context's `follows:` and `shares:`), and the application answers `glossary` with it and the context map as JSON. `frappe glossary [--json]` prints it as Markdown and caches it in `.caramel/glossary.json`; `frappe contexts [--mermaid]` prints the context map ([ADR 0036](docs/decisions/sweettalk/0036-strategic-design.md)). Nothing to change in an application.
- SweetTalk: the skill `frappe make domain` writes, `.claude/skills/sweettalk/SKILL.md`, now says an entity may hold entities ([ADR 0039](docs/decisions/sweettalk/0039-aggregates.md)) and to add up with `sums` and `groups`, never `SugarORM.sql` ([ADR 0035](docs/decisions/sweettalk/0035-reads-and-rules.md)); it also names `parts:`, `Created`, `once_by:`, `reached`, `pinned_at:` and `requirements`. `frappe make domain` never replaces an application's copy: refresh it with `cp lib/caramel/templates/skills/sweettalk/SKILL.md .claude/skills/sweettalk/`.

### Breaking changes

- **sweet_talk:** keep outside systems out of a body a preview runs (6bf87d7)
- **sweet_talk:** refuse a follows: or shares: the context never uses (246c2f7)

### Features

- **sweet_talk:** read the event log as it stood before a moment (38594e8)
- **sweet_talk:** closed-set values have a member enum (dc11fd4)
- **sweet_talk:** lifecycles read their graph in public (6108555)
- **sweet_talk:** refusals name their field (04251f2)
- **sweet_talk:** preview a change and commit it against the preview (003cccc)
- **sweet_talk:** warn lines in units, confirmed by a preview's fingerprint (ab3f598)
- **sweet_talk:** name a calculation and the rules on its result (c69682c)
- **corretto:** run a calculation's rules on drawn cases (531f6c9)
- **sweet_talk:** count money in its currency with caramel/sweet_talk/money (ebfde28)
- **sweet_talk:** allocate an amount by weights with rules on its parts (a33a61b)
- **sweet_talk:** report the domain with frappe glossary and frappe contexts (2a27b65)

## 0.21.0 - 2026-11-07

### Upgrade notes

- SweetTalk: a `whenever`, service, compensation or deadline may run any number of commands on the one aggregate it changes, and a `create` or a factory followed by a command on the new aggregate counts as one change; a command on a second aggregate still raises `SweetTalk::Boundary`. Two commands on two aggregates called in turn inside one `SugarORM::Repo.transaction` commit and roll back together: that seam is now documented and tested as supported.
- SweetTalk: a command named `finalize` no longer compiles (it would replace the garbage collector's `finalize`); name it for what it does, as in `to wind_up`. `has x : Array(String)` or of any scalar, an attribute named like the tenant association (`has account : …`) or, in an entity, like its parent or `<parent>_id`, and `has tenant`/`has tenant_id` on a tenanted aggregate all fail compilation with a refusal that names the fix.
- SweetTalk: an entity holds entities of its own, at any depth: `entity Mark, means: "…" do … end` inside `entity Slip` with `has marks : Array(Mark)` stores them in `<context>_<aggregate>_<slip>_marks` keyed by `slip_id` (composite with the tenant column in a tenanted context). They load one statement per list per level, save only when a column changed, are deleted children first in one `DELETE` per list per level when dropped, are checked with the aggregate's invariants, and ride in events with their ids. A table name or an entity's `fk_<table>_<parent>_id` over PostgreSQL's 63 bytes fails compilation instead of being truncated silently ([ADR 0039](docs/decisions/sweettalk/0039-aggregates.md)).
- SweetTalk: every aggregate of a tenanted context has `tenant_id : Int64` and `tenant`, the tenant model's row, so rows read under `Caramel::Tenancy.without` say whose they are. An aggregate and an entity read `created_at` and `updated_at` from their rows, nil until the first save. An entity declares its own `never` and `always`, which a command checks after the aggregate's for every entity in its lists. `Line.new(tea: tea, quantity: quantity)` builds an entity by name, so a defaulted attribute may sit anywhere; the positional form stays and gives a default only to trailing attributes. An aggregate may refer to its own type (`has reversal_of : Entry?` inside `Entry`). `has flag : Bool` (not optional) also defines `flag?`; a `moves` state or a specification named like such an attribute fails compilation.
- SweetTalk: a projection's or a process's attribute may default to a value built from one literal (`Cents.new(0)`, `Tins.zero` or a closed-set member such as `Kind.payment`), whose literal becomes the column's SQL default; a default outside the value's bound stops the program at start, and a value with parts or a calendar day still takes no default there (make it optional). `frappe db diff` adds the default to an existing column.
- SweetTalk: `SweetTalk.emitted { … }` returns the events the block's commands dispatched, in dispatch order, and `SweetTalk.emitted(Order::Placed) { … }` those of one class, typed; specs that reopened `SweetTalk.dispatch` or declared a witness context can drop them. A command enqueues its jobs in declaration order (the contexts' and borders' policies, then projections, then processes); Cold Brew starts them in that order and finishes them in any. `whenever Event, attempts: 5, backoff: :linear, base: 2.seconds` on a context, border, projection or process handler, and on `deadline`, sets that job's retry rule for errors other than a refusal. A process declares `finds` and `counts` as a projection does; a process query named `all`, `new` or `allocate`, or with `satisfying:`, no longer compiles. Entities come back from a `find` by id, which is insertion order; an in-memory reorder is not persisted.
- `frappe corretto` takes a whole-run lock, `.caramel/corretto/run.lock`; a second run in the same project prints `Corretto: waiting for another run in this project` and starts when the first ends, so parallel runs no longer share workers and drop each other's databases.
- SweetTalk: a command's save writes the root and each entity only when a column changed, and deletes only the entity rows it loaded and dropped, in one statement per list and none when it dropped none, so a 300-line aggregate no longer costs one statement per line per command. `Order.find(id, entities: false)` and `find?` read the root in one statement; reading a list on it raises `SweetTalk::Unloaded`, naming the fix, and a command on it loads the lists under its lock as every command does.
- SweetTalk: an entity has `Line::Id` and `line.id` once its aggregate is saved. An entity in an event is packed when the command dispatches, after its save, so its JSON carries `"id"` and a handler reads `line.id`, for a factory's new lines too. A job queued before this release holds entities without `id`; `line.id` on one raises.
- SweetTalk: a context declares its own events, `event Renamed, name : String, means: "…"`, for a change no aggregate holds, and a service body emits them with `emit Renamed, name: name`, dispatched in the service's transaction on `sweettalk.<context>.<event>` (behind a tenant's `t<id>:` prefix); the subject is the bound tenant's id under `caramel/tenancy`, else nil, so `Event#__sweettalk_subject_id` is now `Int64?` and a policy job's `subject` param is optional. `emit` in a context anywhere but a service body, and `carries:` on a context event, fail compilation.
- `frappe check` now types every SweetTalk command, factory and service body, called or not: each `to`, `factory` and `service` emits a never-run `__sweettalk_touch_<name>` that `SweetTalk.boot` and the whole-program checks reference. `frappe make domain` writes `SweetTalk.boot` after `require "../app/domain/*"` in `config/application.cr`; an application generated before this release adds that line by hand, or `frappe check` keeps passing bodies nothing calls. A body that never compiled now fails `check` at its own line.
- A generated index name over PostgreSQL's 63 bytes is no longer refused by SweetTalk nor truncated by PostgreSQL: SugarORM names it `index_<table>_on_<cut>_<fnv8>`, the column list cut so the name fits and the FNV-1a hash of the whole name as eight hex digits, so `frappe db diff` plans it once; a database that already holds a PostgreSQL-truncated index gets it dropped and the shortened one created on the next diff.
- SweetTalk: `sums spent_by(member : Account), of: Line.price, where: {member: member, state: :placed}` and `groups priced_by_tea(member : Account), of: Line.price, by: Line.tea, where: {…}` are declared beside `finds` and `counts` on an aggregate, a projection or a process, and add one attribute up in one statement over the live rows of the bound tenant: `of:` names an attribute by symbol or a first-level entity's as `Line.price`, an `Int32`, `Int64` or `Float64` column or a value wrapping a whole number or a decimal with no bound a sum can break; `groups` returns `{by: key, total: sum}` rows ordered by the stored key, `by:` an attribute of the same model stored in one column, or `:state` ([ADR 0035](docs/decisions/sweettalk/0035-reads-and-rules.md)). The cookbook recipe *Sum and group a context's rows* (proved by `scripts/check page-sums`) now uses them. SugarORM gains `sum_text`, `group_sum_text` and `where_in(:field, parent_query)`.
- SweetTalk: `has label : String, unique: true` (or `unique: "sentence"`), `index: true` and `check: {"sql", "sentence"}`, and over several attributes `unique :a, :b, otherwise: "…"`, `index :a, :state` and `check :name, "sql", otherwise: "…"`, declare a unique index, a plain index or a CHECK PostgreSQL keeps ([ADR 0039](docs/decisions/sweettalk/0039-aggregates.md)). A violation is a `SweetTalk::Refusal` with that sentence (an action answers 422); a constraint SweetTalk did not declare stays a `SugarORM::UniqueViolation` or `CheckViolation`. An entity's `unique` is unique within its parent; a projection or process refuses these words. In a tenanted context the tenant column joins every unique index. `frappe db diff` builds a new index `CONCURRENTLY` and adds a check `NOT VALID` then validates it; a table holding duplicates leaves an INVALID index that halts the next diff, so find them first with `GROUP BY … HAVING count(*) > 1`. A command's save now deletes the entity rows it dropped before it writes the root and the kept entities, so an entity replaced by one with the same unique value saves.
- SweetTalk: `value Cents, Int64, at_least: 0, otherwise: "A balance cannot go below zero.", means: "…"` refuses every value outside its bounds with that sentence, wherever the value is built, in place of the generated one; `otherwise:` goes with `at_least:`, `at_most:`, `within:`, `matches:`, `length:` and `one_of:`, and with a decimal's bounds, while a decimal's shape refusals keep theirs and a value without bounds, a day, a document or a value with parts refuses the word at compile time. The database check is unchanged ([ADR 0039](docs/decisions/sweettalk/0039-aggregates.md)).
- SweetTalk: `unit post(journal : Journal::Id, segments : Array(Segment::Id)), changes: [Journal, Position, Segment], locks: [journal, segments], returns: Nil, means: "…" do … end` in a context declares a unit: one transaction that locks the rows `locks:` names first, one statement per table in table then id order, runs its commands on the aggregates `changes:` lists, then its own `never`/`always` lines over the set, and rolls everything back on any error, reloading every aggregate instance it touched. A command on a type outside `changes:`, or on an existing row that was not locked, raises `SweetTalk::Boundary`; a unit inside a command, a factory or another unit raises too; inside a service or a handler it counts as that handling's one change. `SweetTalk.lock(*ids)` is the same ordered lock for your own `SugarORM::Repo.transaction` and raises `ArgumentError` outside one. `unit` in an aggregate, entity, projection, process or kernel, without `means:`, or naming a foreign aggregate without `follows:` fails compilation ([ADR 0046](docs/decisions/sweettalk/0046-transactions.md)).
- SweetTalk: `SweetTalk::Unit` and `Fiber#__sweettalk_unit`, the row batch of a projection's or process's handler, are now `SweetTalk::Work` and `Fiber#__sweettalk_work`; a spec that called `SweetTalk.__sweettalk_unit { … }` calls `SweetTalk.__sweettalk_work { … }`. `publishes` may name a unit.
- SweetTalk: `value Rate, Decimal(20, 8), at_least: "0", at_most: "1", means: "…"` is a decimal value, a `BigDecimal` kept exact in a `numeric(20,8)` column through the new `SugarORM::DecimalCodec(P, S)` with its bounds as a CHECK named after them ([ADR 0040](docs/decisions/sweettalk/0040-values.md)). It is opt-in: `require "caramel/sweet_talk/decimal"` before the domain links GMP, and a program without it never does. Bounds are decimal text; a bound that is not, or written past S decimals, fails compilation. `Rate.new("0.05")` reads digits with a point and refuses other text, a value the column would round or overflow, then one outside the bounds; ranges, `order:`, `counts` and specifications read it as a number; in JSON, events, jobs and contract fields it is the string `"0.05"`. `value Evidence, Json(Snapshot), means: "…"` (a `JSON::Serializable` type) or `value Note, Json, means: "…"` (`JSON::Any`) is a JSON value kept whole in a `jsonb` column; `where:` asks only equality or `nil`, a range fails compilation and `order:` on it is refused. A projection's or process's decimal or JSON attribute takes no default, so make it optional. `value Grams, Float64` now fails with `wraps Int32, Int64, String, Date, Decimal(P, S) or Json(T)`.
- SugarORM: `require "sugar_orm/decimal"` adds `SugarORM::DecimalCodec(P, S)` (`field rate : BigDecimal, codec: SugarORM::DecimalCodec(20, 8)`), orderable, writing plain digits and raising `ArgumentError` at the write for a value past S decimals or P − S digits; `sugar_orm` itself does not require it, so GMP stays unlinked by default.
- SweetTalk: `context Billing, event_log: true, means: "…"` keeps every event of the context, and of the kernels it shares, in `billing_events`, one row written in the command's or service's transaction (`event_id`, `aggregate`, `name`, `subject_id`, `occurred_at`, `actor`, `cause_id`, `flow_id`, `fields` jsonb), part of the derived schema so `frappe db diff` creates it, tenanted like the context's rows. `Billing.logged(Invoiced, subject:, since:, limit:)` reads typed events oldest first, `Billing.logged(subject:)` every class as `SweetTalk::Event`, and `event_log: 90.days`, or any whole number of days or weeks, keeps each event that many days, pruned hourly by a Cold Brew schedule named `sweettalk:prune:billing_events`. A context without the keyword logs nothing ([ADR 0041](docs/decisions/sweettalk/0041-events.md)).
- SweetTalk: `SweetTalk.rebuild(Billing::Sales)` empties a projection and replays the events it follows from its context's log under `pg_advisory_xact_lock`, leaving an event a queued job of its handlers still has to apply to that job, and returns `SweetTalk::Rebuilt` (`replayed`, `deferred`, `oldest`); it covers only events logged since `event_log: true` was set, and a handler that reads present state replays against present state. A projection whose context keeps no log, or that follows an event the log does not keep, fails compilation. A projection whose context keeps its log a number of days does not compile. `whenever Order::Placed, after: Sales do … end` runs a handler only once the named projection's, process's or context's handler of the same event has committed: the command does not enqueue it; the predecessor's job enqueues it in its own transaction, and a refused or permanently failed predecessor never releases its followers. An `after:` naming an owner that does not follow the event, a predecessor with `each:`, or a circle of `after:` fails compilation.
- SweetTalk: `event Printed, number : String, till : String, older: {till: "front"}` gives the value a queued job or a logged row stored without the field reads ([ADR 0041](docs/decisions/sweettalk/0041-events.md)).
- SugarORM: a foreign-key violation (SQLSTATE 23503) is now `SugarORM::ForeignKeyViolation` with `table` and `constraint`, a serialization failure (40001) `SerializationFailure` and a deadlock (40P01) `DeadlockDetected`, both `TransactionConflict`, each keeping PostgreSQL's error as its `cause`; a rescue of `PQ::PQError` for those codes rescues the new class instead. `Repo.transaction(retries: 2) { … }` runs the block again after a conflict, outside a transaction only. A `has_one` preload reads one row per owner, the lowest primary key. New terminals: `min_text`, `max_text`, `avg_text`, `group_count(:by)`, `joins(:parent)`, `joins(:parent, query)` with `order_by_joined(:parent, :field)` for a `belongs_to`, `each_batch(size)` and `page(size, after:, direction:)` ([ADR 0007](docs/decisions/0007-sugarorm.md)). `frappe make resource` generates a Destroy that answers 409 "… is still in use" when a foreign key stops the delete, with an `in_use` message in the resource's locale catalog; an app generated before this release adds the `rescue SugarORM::ForeignKeyViolation` and `conflict(…)` to its Destroy by hand.
- SweetTalk: `create` now announces `Created` in the same transaction, an event of the aggregate on `sweettalk.<context>.<aggregate>.created` that carries every attribute, so a `whenever` follows it, an `event_log: true` context keeps it and `SweetTalk.emitted` lists it; the glossary gains a term per aggregate without a factory, and a `create` writes a log row. Declare `event Created, carries: [member], means: "…"` to carry some attributes only; a declared `Created` that lists fields, or a `Created` channel past PostgreSQL's 63 characters (42 with `caramel/tenancy`), fails compilation, and an aggregate with a factory has neither ([ADR 0041](docs/decisions/sweettalk/0041-events.md)).
- SweetTalk: `has kind : Kind, parts: {payment: [payee], net_settlement: [payee, leg]}` ties optional attributes to the members of a closed-set value: one CHECK per member of the value, `check_<table>_<attribute>_<member>_<hash>`, holds the parts the member lists set and every other listed part null, a `never` refuses the same in Crystal with “Settlement kind payment holds payee and no leg”, and `as_payment` reads the member's parts as a named tuple, raising `TypeCastError` for another member. `frappe db diff` adds each check `NOT VALID`; find the rows that break one with `SELECT id FROM <table> WHERE NOT (<sql>)` first ([ADR 0039](docs/decisions/sweettalk/0039-aggregates.md)).
- SweetTalk: `unit post(key : String, …), once_by: key, otherwise: "…"` runs once per operation key: the first run keeps the key, a fingerprint of the other arguments and its result in `<context>_operations` (a new table `frappe db diff` creates, tenanted like the context's rows, kept forever), a repeat with the same arguments answers the first result without running, a repeat with other arguments is refused with the `otherwise:` sentence, and an error rolls the claim back so a retry runs again. An aggregate in the other arguments or in `returns:`, an `otherwise:` without `once_by:`, or a key that is not text fails compilation ([ADR 0046](docs/decisions/sweettalk/0046-transactions.md)).
- SweetTalk: `Books.reached(event)` returns the events that followed from an event, read from every context's log by `cause_id`, oldest first, as `SweetTalk::Reached` (`events`, and `by_subject` grouping by aggregate and id); the walk passes only through logged events and raises `ArgumentError` for an event its log does not keep. `has rules : Setup::Rules, pinned_at: :finalized` copies the referenced aggregate as JSON into a new column `rules_pinned` when a mover enters the state, read through `pinned_rules` as a read-only copy that raises `SweetTalk::Boundary` for a command; the column is added by `frappe db diff` ([ADR 0041](docs/decisions/sweettalk/0041-events.md)).
- SweetTalk: `requirements "AC-01", "AC-02"`, in the domain module before its first context, lists requirement ids, and `assures: "AC-12"` (or a list) on a `never`, an `always`, a `specification`, a `unit` and a unit's own `never`/`always` says which ids a line answers; an id the module does not list fails compilation. `SweetTalk.declared_requirements` returns each id with what assures it, `frappe requirements [ID]` lists them (the application answers `requirements [ID|--ids]`), and a `frappe corretto` run with no paths now fails when every worker passed but an id appears in no example's full description, as in `it "refuses an unbalanced entry (AC-12)"`; each worker writes the descriptions it ran to `.caramel/corretto/w<N>.examples`. An application that declares no requirements is not checked ([ADR 0035](docs/decisions/sweettalk/0035-reads-and-rules.md)).

### Breaking changes

- **sugar_orm:** typed conflicts, transaction retries, joins, aggregates and keyset reads (9745800)
- **sweet_talk:** create announces Created (9eea27d)

### Features

- **sweet_talk:** wave A of the SweetTalk issues (e3269f7)
- **sugar_orm:** shorten a generated index name over 63 bytes deterministically (373023d)
- **sweet_talk:** wave B of the SweetTalk issues (812e0d3)
- **sweet_talk:** database constraints (ADR 0039) and units (ADR 0046) (a7561c0)
- **sweet_talk:** decimal and JSON values (ADR 0040) and the event log (ADR 0041) (8e60b1f)
- **sweettalk:** declared sums and groups (91f24d6)
- **sweettalk:** entities hold entities at any depth (1a0b236)
- **sweettalk:** otherwise: on a value's bounds (2f8f91b)
- **sweet_talk:** exact rebuilds, declared log retention and older: (ADR 0041) (5372461)
- **sweet_talk:** kinds with parts (ae7f7a4)
- **sweet_talk:** units that run once (c13a0dc)
- **sweet_talk:** reached events and pinned references (4703a23)
- **sweet_talk:** requirements and assures (8203391)

### Fixes

- **frappe:** one frappe corretto run per project at a time (aecae82)

## 0.20.0 - 2026-10-28

### Upgrade notes

- SweetTalk: `kernel Money, shared_by: [Pricing, Billing], means: "…" do … end` declares a shared kernel, a module of `value` and `aggregate` declarations that two or more named contexts or kernels share; each sharer says `shares: Money` (or `shares: [Money, Calendar]`), naming kernels declared before it. Only a sharer may name `Money::` types, run its aggregates' commands or react to its events, a kernel may not name a context or reach `Caramel::Outbound`, and every value or aggregate of a kernel that nothing else in it uses must be named by two or more sharers; each refusal fails compilation at the line that causes it. A kernel stores like a context (`money_vouchers`), belongs to the tenant under `caramel/tenancy`, appears in the glossary with kind `kernel`, and draws a `kernel` edge in the context map ([ADR 0036](docs/decisions/sweettalk/0036-strategic-design.md)). Nothing changes for a program without one.
- `APP_ORIGIN` is normalised once: the host is lowercased and an explicit `:443` dropped, so `https://Example.com:443` works, and a request whose `Host` or `Origin` header differs from the origin only in case or by `:443` is accepted instead of answering 421 or 403. `Caramel::CSRF#origin` returns the normalised form (`https://example.com`).
- A session write that would take the `__Host-caramel_session` cookie past 4096 bytes (`session["key"] = value`, `merge!`, `update`, `put`, `put_if_absent` or `transform_values!`) raises `Caramel::Session::Overflow` at the write and leaves the session as it was, so an action fails there instead of answering 500 after the records it wrote committed. `session` is now a `Caramel::Session::Data`, a `Hash(String, String)` subclass; `Caramel::Session.fits?(data)` and `.cookie_bytes(data)` say whether and how big a hash would encode, and `Session#encode` still raises `Overflow` for a hash built some other way.
- An `update` whose changeset changes nothing no longer reports success without a query: it writes nothing (no `updated_at` bump, no version increment) but reads the row by key, tenant and loaded version, so a row deleted meanwhile adds `Record no longer exists` under `_base` and, on a versioned schema, a stale copy adds `Record changed since you loaded it` with `stale?` true. Code that relied on a no-change update of a missing row being `saved?` must handle the error.
- `SugarORM::Migrator#migrate` no longer lets a failing `pg_advisory_unlock` replace the migration's own error: when the connection broke mid-run the statement's exception (typically `DB::ConnectionLost`) propagates, and the unlock failure is one line on the migrator's warnings IO; the session-level lock dies with its session anyway.
- Cold Brew's schedule lease takes its advisory lock in Caramel's two-key namespace (`Caramel::ColdBrew::Scheduler::LOCK_NAMESPACE`, `hashtext(name)`), so it no longer meets an application's own `pg_advisory_lock(n)`. A schedule block that raises now counts its period as run, so the next attempt comes after its span instead of within a minute; a block that must retry sooner should enqueue a job.
- Crema's metrics recorder upserts each window's `caramel_metrics` rows in `(kind, key)` order, so a web process and a worker flushing the same minute no longer deadlock and drop a window.
- **Breaking:** `Caramel::Outbound` resolves the host of a direct call first and raises `Caramel::Outbound::Blocked` when any resolved address is loopback, private (RFC 1918, 100.64/10, fc00::/7), link-local, multicast or reserved, classifying v4-mapped and NAT64 addresses by their embedded IPv4; it then connects to the vetted address itself, so DNS rebinding cannot swap it. An application that calls a service on a private network sets `Caramel::Outbound.allow_private = true` at boot; calls through `Outbound.proxy`, such as Corretto's wire proxy, are not checked. Every call reads at most 10 MiB of response (`Caramel::Outbound::TooLarge`) and finishes within 60 s in all (`IO::TimeoutError`), on top of the 5 s connect and 30 s read timeouts; `Outbound.max_response_bytes` and `Outbound.deadline` change those limits. Requests send `Accept-Encoding: identity` unless the caller sets one, and bodies are no longer decompressed.
- **Breaking:** the `__Host-caramel_session` cookie carries the second it was signed and reads as empty 14 days after its last write (`Caramel::Session::MAX_AGE`; `Caramel.build(..., session_max_age:)` or `Application.new(..., session_max_age:)` change it) or when signed more than a minute ahead of the clock. It is re-signed only when an action changes the session, so the window is absolute from the last write; it stays a browser-session cookie with no `Max-Age`. Cookies in the previous format read as empty, so every user signs in again once. `Session.new` takes the `Array(Bytes)` of `CSRF#derive_keys("session")`, and the largest session shrinks by 11 bytes.
- `APP_SECRET_PREVIOUS` (comma-separated, each at least 32 bytes) lists secrets `APP_SECRET` replaced: sessions and CSRF tokens they signed still verify, new ones are signed with the current secret, and a changed session is re-signed with it; unset it once 14 days have passed. `Caramel::CSRF.new(secret, origin, previous)` and `CSRF#derive_keys(purpose)` expose this; `derive_key` (Crema's debug key) stays current-only. `.env.test` may not set `APP_SECRET_PREVIOUS`.
- `serve`, `work` and `seed` start when the database journal holds migrations the binary lacks, printing `WARNING: the database holds migrations this binary lacks (vN, …); starting anyway` on standard error, so an old process restarted after the new binary ran `migrate` keeps serving until cutover. A migration the binary has but the journal lacks still exits 1 with `Pending migrations. Run frappe migrate first.`; `migrate` and `lint` still refuse a journal ahead of them. `SugarORM::Migrator#pending` takes `allow_ahead : Bool = false` and `Migrator#ahead` lists the versions the binary lacks.
- The zero-lock linter gains rules `drop-table`, `truncate`, `rename-table`, `alter-column-type`, `set-not-null`, `constraint-not-valid`, `concurrent-drop-index`, `bulk-write` and `hidden-ddl`, and reads `DO $$…$$` bodies, `$tag$` quotes and `E'…'` escapes. `frappe migrate` and `frappe db diff` may now refuse hand-written migrations that passed before; each refusal names the rule, the statement and the remedy, a table created in the same migration stays exempt, and `--dev-override` is unchanged. A refusal the author means to overrule takes the line `-- caramel:allow RULE SUBJECT` above the statement (the table, `table.column`, or the index for `concurrent-drop-index`); `-- caramel:allow-drop` and `-- caramel:allow-rename` keep working. `frappe db diff` writes `-- caramel:allow alter-column-type table.column` above the checked text-to-date retype.
- Framework migration `20260927000007 index_caramel_jobs_locked_and_claim` adds `caramel_jobs_locked`, which the stale-lock release uses, and `caramel_jobs_claim`, which the claim walks instead of sorting the due backlog. A partitioned table refuses `CREATE INDEX CONCURRENTLY`, so `frappe migrate` builds them plainly, holding a SHARE lock on each job partition for the build; run it when the queue is quiet.
- A job lock whose database session is gone, or whose PID now belongs to a session started after the lock, is released by the next maintenance pass, within a minute, instead of after 15 minutes; `Maintenance.new(stale_after:)` defaults to zero. Maintenance runs every step of a pass even when one raises (reported as handled) and creates partitions first. `caramel_jobs.last_error` never holds NUL bytes or invalid UTF-8; when a failure write raises, Cold Brew stores the class alone, and if that raises too it clears the lock so the job runs again.
- Idle worker fibers poll every second (was 50 ms) and are woken at once by the enqueue's `pg_notify('caramel_jobs', queue)` through the process's PubSub broker; `Worker.new(idle:)` keeps the old interval, and a process without a broker polls only.
- `Caramel::SSE.relay(io, updates, event:, heartbeat:)` writes a subscription's payloads as events and a `: ping` comment after each 15 seconds without one (`Caramel::SSE::HEARTBEAT`), so a stream whose client went away ends at the next heartbeat instead of at the next event; `Caramel::SSE.comment(io, text)` writes one comment line. Replace `loop { Caramel::SSE.write(io, event: …, data: updates.receive) }` with `Caramel::SSE.relay(io, updates, event: …)`; with `relay`, a subscription that closes ends the stream normally. The PubSub broker runs `SELECT 1` on its LISTEN connection every 30 s and reconnects when the acknowledgement does not arrive within 5 s.
- Crema redaction also removes the `user:password@` of any URL, `Cookie`/`Set-Cookie` lines and the values of PostgreSQL's `Key (…)=(…)` detail from error messages and backtraces. The OTLP exporter normalises `db.query.text` before sending (strings and bare numbers become `?`, comments go, the text is cut to 500 bytes; `$n` binds stay). Text log lines escape control characters as `\n`, `\r`, `\e` or `\xNN` and quote the value, so client input cannot forge a line. `Caramel::Crema.trust_trace_context = false` (or `CARAMEL_TRUST_TRACE_CONTEXT=0`) ignores inbound `traceparent` and `X-Request-ID`, so a client cannot force sampling. An `http://` OTLP endpoint off the loopback interface with `OTEL_EXPORTER_OTLP_HEADERS` set logs `OTLP headers are sent in clear to HOST; use an https endpoint` at start.
- **Breaking:** a route inside the `tenant` block fails compilation unless its action, or a parent, declares `ingress authenticate: :method?`, or the action declares the new `ingress open: true`. Add one to every existing tenant action; `frappe routes` prints `[open]` for open routes. `ingress open: true` cannot combine with `authenticate:` and cannot be declared under a parent that authenticates.
- `frappe make tenancy` writes `member?` into `app/actions/application_action.cr` (true when `session["accounts"]`, the slugs this session signed up, names the tenant), guards the tenant home with `ingress authenticate: :member?`, and its sign-up action joins the session; the generated `tenant_session(slug)` signs up the slug through `/accounts`. `frappe make resource` in a multi-tenant application writes `ingress authenticate: :member?` into every tenant action, and its request spec proves 404 for another tenant's member and 401 for a non-member. Replace `member?` with a membership table as the sessions recipe shows.
- Every git dependency in `shard.lock` is locked to the commit its tag pointed at, in Shards' own form `version: 0.31.0+git.commit.<sha>`; `scripts/shards install` fails when a pinned shard was installed at another commit, and `scripts/check shard-pins` refuses an unpinned entry. An application generated from a release tag locks Caramel's commit (`version: 0.20.0+git.commit.<sha>`) and copies the framework's pinned entries. An existing application adopts the pins without `shards update`: copy the `pg`, `db`, `blueprint` and `lexbor` entries from this release's `shard.lock` into yours, add `+git.commit.<sha>` (the release tag's commit) to the caramel entry, then run `frappe setup`; `shards update` strips the pins, so update a dependency by writing its tag's commit into the lock instead. `frappe lsp install` rebuilds crystalline once, with its `lsp` dependency pinned and verified.
- `frappe build` writes two files beside the artifact: `SHARD-….tar.gz.sha256`, which `sha256sum -c` or `shasum -a 256 -c` verifies, and `SHARD-….tar.gz.sbom.json`, a CycloneDX 1.5 bill of materials naming the application at its commit, the Crystal version, each shard with its version and commit, and the musl, gc, gmp, OpenSSL, pcre2 and zlib versions linked into the binary, with the image digest under `properties`. The artifact path is still the only line on standard output. `CARAMEL_BUILD_IMAGE`, set where `frappe build` runs, replaces the pinned build image, for example with one carrying a patched OpenSSL; it must name the image by digest (`…@sha256:<64 hex>`) or the build exits 1.
- `frappe corretto` reports each preparation phase with its duration (`Corretto: template checked in 0.0s`, `template migrated`, `worker databases cloned`, `workers finished`, `workers dropped`), whether each worker's spec binary was reused or built, and ends with `Corretto: M of M workers passed in <total>`; a script that matches that line exactly needs the ` in <duration>` suffix. Worker output that stays on one line for five seconds, such as progress dots, is forwarded as far as it goes.
- Latte's runtime directory moved from `/private/tmp/caramel-<uid>-<digest>` to `~/Library/Caches/Caramel/<digest>`, which another user cannot pre-create. Stop a daemon from an earlier release with that release's `latte stop` before starting this one, and restart `frappe dev` sessions started under the old path. Latte refuses with `runtime_path_too_long` when a home directory would push a socket path past macOS's 103 bytes. `scripts/crystal` keeps its OpenSSL alias under `$TMPDIR`. The trace collector answers 421 to a request whose `Host` is not `127.0.0.1`, `localhost` or `[::1]` with its port, and keeps at most 64 MiB of traces. `latte trust install` refuses, naming the file, when a key under `services/caddy/storage/pki/authorities/caramel/` is not an owned file of mode 0600.
- Latte's DNS, HTTP and HTTPS listeners move with `CARAMEL_LATTE_DNS_PORT`, `CARAMEL_LATTE_HTTP_PORT` and `CARAMEL_LATTE_HTTPS_PORT` (1024 to 65535; defaults 15353, 18080, 18443). With `CARAMEL_HOME` a second Latte runs beside yours; the resolver and the relay serve the default ports only, and such a Latte's HTTP listener redirects to its own HTTPS port. `frappe services start` refuses before starting anything when a listener a service needs is held, naming the owner (`DNS port 15353 is in use by coredns (pid 22064)`, `port_in_use`); a service already running keeps its port. `scripts/check latte-daemon` runs on free ports of its own, so no check needs your own Latte stopped.

### Breaking changes

- **core:** tenant routes fail closed; make tenancy generates a membership check (34cdf36)

### Features

- **core:** session issue time with a 14-day window, and APP_SECRET_PREVIOUS (18b073d)
- **core:** refuse private addresses, cap responses and bound Outbound calls (9336008)
- **sugar_orm:** lint destructive and blocking DDL, read dollar quotes (db8e7a9)
- **frappe:** write a checksum and an SBOM beside the build artifact; CARAMEL_BUILD_IMAGE (a6cfd85)
- **frappe:** report Corretto phases with durations and relay partial lines (3f464c4)
- **latte:** configurable DNS, HTTP and HTTPS ports, and a port preflight naming the owner (3c8df84)
- **sweet_talk:** shared kernels that named contexts share (bd2c6cf)

### Fixes

- **crema:** upsert a window's metrics rows in (kind, key) order (d190afe)
- **core:** normalise APP_ORIGIN and match Host and Origin case-insensitively (eb9631b)
- **cold_brew:** namespace the schedule lease lock and count a failed run (89521c3)
- **sugar_orm:** keep a migration's error when the unlock in ensure fails (498de01)
- **sugar_orm:** read the row on an update with no changes (a92d4bf)
- **core:** refuse a session write past 4 KB at the write (b17a6a4)
- **sugar_orm:** start serve, work and seed against a journal that is ahead (0c955a8)
- **crema:** widen redaction, normalise exported SQL, escape text logs, trust switch (b451691)
- **cold_brew:** ping the LISTEN link and heartbeat SSE streams (9aca278)
- **cold_brew:** index the queue for release and claim, isolate maintenance, wake on enqueue, never strand a job (e71c9d6)
- **latte:** private runtime directory, collector Host check and byte ceiling, CA key mode (c1c55ae)

## 0.19.0 - 2026-10-25

### Upgrade notes

- SweetTalk: `value Day, Date, means: "a calendar day"` is a real calendar day, from year 1 to 9999, over `SugarORM::Date` (`day.raw`), stored in a `date` column through `SugarORM::DateCodec`, so `has settled_on : Day`, `has returned_on : Day?` and a `part` of a value with parts each get one, and a text column that held a day, such as a former string value, is retyped by the check-first migration `frappe db diff` already derives. `where: {settled_on: from..to}` in `finds`, `counts` and `specification` takes a closed, beginless or endless range of days, `order: {settled_on: :desc}` sorts by day, and an event field and a Cold Brew job carry it as `YYYY-MM-DD`. A day is that text in JSON too, and a contract field binds it from that text with `Day must be a calendar day written YYYY-MM-DD, as in 2026-02-28` as its error. `Day.new("2026-02-30")` refuses, `Day.new(2026, 3, 1)` and `Day.of(time)` (the time's own calendar day, with no conversion to UTC) build one, `day + 7`, `day - 7` and `day - other` move and count by days, and days compare and sort. There is no `Day.today`: a command takes the day it means as an argument. A `has` reaches a codec through a value's `SWEETTALK_CODEC`; only `Date` names one so far ([ADR 0040](docs/decisions/sweettalk/0040-values.md)).

### Features

- **sweet_talk:** keep a calendar day in a date column (dbb8638)
- **sweet_talk:** read a calendar day in finds, counts, specifications and events (f925c5b)

## 0.18.0 - 2026-10-25

### Upgrade notes

- A codec may now name the `date` column type, and `SugarORM::Date` with `SugarORM::DateCodec` stores a calendar day in it: `field due_on : SugarORM::Date, codec: SugarORM::DateCodec`. A `Date` is a year, a month and a day with no time of day and no zone; `Date.parse` reads only `YYYY-MM-DD`. A `date` column read in a session whose `DateStyle` is not ISO, or holding `infinity` or a BC date, raises ArgumentError instead of guessing a day. `frappe db diff` creates and compares the column like any other. A codec that declares `ORDERABLE = true` before its schema, as `DateCodec` does, lets keyword `where` take a Range on that column (`where(due_on: first..last)`); the numeric, `jsonb` and `text` codecs still take only a value or `nil` ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- A text column that the schema now declares `date` (a field with `SugarORM::DateCodec`) no longer halts `frappe db diff`: the diff derives a migration that locks the table, counts the values that are not a calendar day written `YYYY-MM-DD` and stops with that count and up to five of them if there are any, then drops the column’s default and runs `ALTER COLUMN … TYPE date USING "col"::date`. The retype rewrites the table under an exclusive lock, and the check needs PostgreSQL 16 or newer. Every other type change, including `date` back to `text`, still halts ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- SweetTalk: a type followed by `?` makes a `has` attribute optional for every type it takes. `has owner : Setup::Owner?` stores a nullable `owner_id` foreign key and its getter returns the id or nil, `has settled_by : Teller?` a nullable column of its raw type, and `has leg : Money?`, a value with parts, one nullable column per part with a `CHECK` that every part is set or none is (`check_<table>_<attribute>_all_or_none_<hash>`, the hash of the value's part names, so a part added replaces it), which loading such a row also enforces. A command points a reference with its new private writer, `self.owner = other` (the aggregate, the record or its id, or nil when optional); a projection's `whenever` handler assigns `row.owner = other` on the row it holds, and `@owner = other`, `@owner ||= other` or a multiple assignment in a command, factory, process step, compensation or deadline, which would declare a stray instance variable, does not compile; a projection's key has no writer. `where: {owner: nil}` in a `finds`, `counts` or `specification` asks for the rows where it is not set, and does not compile for an attribute that is not optional. A projection's or a process's `key` cannot be optional, and a factory takes an optional attribute declared before a required one. Use `?` for what a thing may lack: a column only some kinds have belongs in a value with parts or a state, and a rule that ties one attribute to another stays a `never` ([ADR 0039](docs/decisions/sweettalk/0039-aggregates.md)).
- **Breaking:** a SweetTalk optional attribute now defaults to nil, including the existing `has note : String?`. A factory or `create` that did not set it used to fail with "factory does not set note" and now leaves it nil, so code that relied on that error no longer gets it. `order: {x: :desc}` on an optional column sorts the rows with no value first, and `:asc` last, as PostgreSQL does.
- **Upgrade, SweetTalk:** the new CHECKs and a new foreign key are added by `frappe db diff` `NOT VALID` and validated in a later step, so existing rows that break one stop `frappe migrate`. Find them first: for an optional value with parts, `SELECT id FROM <table> WHERE num_nonnulls("<attribute>_<part>", …) NOT IN (0, <parts>)`; for a foreign key added to a column that held ids, `SELECT t.id FROM <table> t LEFT JOIN <target> o ON o.id = t."<attribute>_id" WHERE t."<attribute>_id" IS NOT NULL AND o.id IS NULL`.
- SweetTalk: `value Kind, String, one_of: %w[payment receipt], means: "…"` is a string value that is one of a closed list, written once. It refuses another text, adds `Kind.all`, `Kind.includes?(text)`, `Kind.payment` and `kind.payment?`, and every column that stores it gets `check_<table>_<column>_one_of_<hash>`, which changes with the list, so `frappe db diff` replaces it when a word is added or removed; `database_check: false` keeps the list in Crystal only. The check is added `NOT VALID` like the others, so a row outside the list stops `frappe migrate`: find it with `SELECT id FROM <table> WHERE "<column>" IS NOT NULL AND "<column>" NOT IN (<words>)`. It takes neither `matches:` nor `length:`, and a word that names a method the value, every object or Crystal already has, such as `all`, `name` or `end`, does not compile. The compile error for a string value's unknown options now names `one_of:` ([ADR 0040](docs/decisions/sweettalk/0040-values.md)).
- SweetTalk: `event Settled, carries: [kind, amount, owner], means: "…"` takes one field for each attribute or derived value named, of its type, and `emit Settled` reads them from the aggregate when it runs, so no command restates them. A name the aggregate lacks above the event, a name twice, or one named like the event's metadata does not compile, and neither does an `emit` that gives a carried field, which would say what the aggregate does not hold. An optional field a job queued before it existed lacks reads as nil. `carries:` makes the event a snapshot of the aggregate, so renaming or retyping a carried attribute changes the payload of jobs already queued; a rename is safe only when the new attribute is optional, as the ADR says ([ADR 0041](docs/decisions/sweettalk/0041-events.md)).

### Breaking changes

- **sweet_talk:** store optional attributes of every type (3756660)

### Features

- **sugar_orm:** store a calendar day in a date column with SugarORM::DateCodec (15f579c)
- **sugar_orm:** let a codec that declares ORDERABLE take a Range in where (5480a6a)
- **sugar_orm:** derive the retype of a text column to date after checking every value (e55ce96)
- **sweet_talk:** closed-set string values (d6fd866)
- **sweet_talk:** events that carry attributes by name (f6251df)

### Fixes

- **sweet_talk:** close the review's gaps in optional attributes and carried events (b5c45ab)
- **sweet_talk:** keep hash rockets and comparisons out of the stray-write scan (02f1c1f)

## 0.17.0 - 2026-10-24

### Upgrade notes

- Public files are now streamed with `Content-Length`, `ETag` and `Last-Modified`, answer 304 to a current `If-None-Match` or `If-Modified-Since`, and carry `Cache-Control: public, max-age=31536000, immutable` when the name has a three-part version (`htmx-4.0.0.min.js`) and `no-cache` otherwise. `public/.well-known/` files are served, and any other path with a hidden segment (`/.env`, `/.something`) now goes to the router instead of answering 404 in the static layer, so a route such as `/.well-known/change-password` is reachable. A file that cannot be read answers a 500 with the security headers. Ranges are not supported ([ADR 0032](docs/decisions/0032-production.md)).
- Caramel now pins Crystal 1.22.1, which fixes io_uring event loop hangs, `OpenSSL::SSL::Options::ALL` and the `Content-Length` regressions of 1.22.0. Installing this release sets up a new toolchain directory, so its first builds start with an empty compiler cache. If you use the editor tools, run `frappe lsp install` again after installing. New applications declare `crystal: ">= 1.22.1"` in `shard.yml`, and `frappe build` compiles in `crystallang/crystal:1.22.1-alpine`. The toolchain also moves to OpenSSL 3.6.5, which fixes the advisories of 3.6.4.
- Cold Brew's pool now holds four spare connections beside the worker fibers instead of one: one for maintenance, two for schedule blocks, and one for Crema's recorder and console. A slow schedule block no longer makes maintenance and the other schedules fail their checkout. At most two schedule blocks run at once in a process, and a third due block waits for one to finish. A `serve` or `work` process may now hold three more connections, up to `CARAMEL_POOL_SIZE` + queues × `CARAMEL_WORKER_CONCURRENCY` + 5, so check the runtime role's limit of 24 against the processes you run during a deploy. The most worker fibers across all queues is 28, down from 31, and `CARAMEL_WORKER_CONCURRENCY` above that limit now stops the process at start ([ADR 0032](docs/decisions/0032-production.md)).
- **Breaking for direct callers:** every request to the ops socket must carry the per-start key in `<socket>.key` (mode 0600, new at each start, removed at stop). Anything that talks to the socket without `APP ops` (`curl --unix-socket`, scrapers) must send `Authorization: Bearer $(cat SOCKET.key)`; Prometheus uses `authorization: credentials_file: SOCKET.key`. A request without the key answers 401. `ops console` prints a URL containing the key, and a TCP forward without that URL gets 401 ([ADR 0027](docs/decisions/0027-crema.md)).
- `frappe setup --no-migrate` installs dependencies and registers the site but leaves the development database unchanged, and prints that migrations were skipped and that `frappe migrate` applies them; `setup` without the flag still applies pending migrations ([ADR 0001](docs/decisions/0001-toolchain-and-setup.md)).
- With `caramel/tenancy` and no tenant bound, a cache key or PubSub channel name that starts with `t<id>:` now raises ArgumentError (inside `Caramel::Tenancy.without` it is allowed), and `Caramel::Cache.clear` deletes only the bound tenant's keys; with none bound it deletes only keys with no tenant prefix, and inside `without` every key. Wrap an app-wide clear in `without` ([ADR 0025](docs/decisions/0025-tenancy.md)).
- `APP db roles` (and `DatabaseRoles.role`) now validate role and database names themselves, keep a password out of the `DO $` body, and the script fails before any grant when a role that already exists has SUPERUSER, CREATEDB, CREATEROLE, BYPASSRLS or REPLICATION. Run it with `psql -v ON_ERROR_STOP=1`; the role that runs it stays a member of both roles until you revoke them ([ADR 0032](docs/decisions/0032-production.md)).
- `frappe lint` and new applications' `.ameba.yml` enable `Caramel/SourceTreeRead`, which reports a `File.read`, `File.open` or `Dir.glob` whose arguments contain `__DIR__`; a release artifact holds no source tree, so such a read fails only in production. Add the block to an existing application's `.ameba.yml` to adopt it. The deploy guide now says what the artifact holds and how to embed a file with `read_file`.
- A record is written as JSON only with the columns its schema's `json` line lists, such as `json :id, :title, :created_at, :updated_at`, where it wrote every column. Every model an action returns, or any other code writes as JSON, needs a `json` line; compilation fails without one and the error names the model. `frappe make resource` writes the line for new resources, listing the id, its fields and the timestamps, never the tenant column ([ADR 0007](docs/decisions/0007-sugarorm.md)).
- `Caramel.content_security_policy` (in `config/application.cr`) changes the Content-Security-Policy of every response, `content_security_policy` in an action changes one response's copy, and `csp_nonce` adds a per-response nonce to `script-src` and `style-src`. A header an action sets itself is kept. `serve` now sends `Strict-Transport-Security: max-age=31536000` when `CARAMEL_ENV` is production or unset, so a proxy that added it can stop; it is never sent in development or test ([ADR 0032](docs/decisions/0032-production.md)).
- At the first SIGTERM or SIGINT, `serve` now stops claiming jobs and ends every PubSub subscription, so a server-sent events stream ends instead of holding the process for the whole drain. `serve` and `work` give requests and jobs in flight `CARAMEL_SHUTDOWN_TIMEOUT` seconds (1 to 3600, default 25) and log what was still running when it passes; `work` used to wait without limit, so raise the setting for jobs that run longer than 25 s. A second signal exits 1 at once. A supervisor allows `CARAMEL_SHUTDOWN_TIMEOUT` plus 5 s before it kills a process ([ADR 0032](docs/decisions/0032-production.md)).
- `frappe dev` no longer hands the development session cookie to any client on the machine. The gateway sets it only on a single-use link, `/__caramel/dev/sign-in?nonce=…`, that `frappe dev` prints as `Toolbar and inspector sign-in (single use): URL` (also with `--no-open`) and opens, and `frappe open` mints a new one while `frappe dev` runs. The inspector pages answer 403 without the cookie, the toolbar says `Not signed in`, and `/__caramel/dev/status` shows an unsigned client only `generation` and `state`; the build-error page stays public. Open a new link after restarting `frappe dev`; Latte.app's Open inspector item needs a signed-in browser ([ADR 0027](docs/decisions/0027-crema.md), [ADR 0012](docs/decisions/0012-latte.md)).
- The TLS client contexts Caramel opens itself (the database connection, `Caramel::Outbound`, the OTLP exporter and Latte's proxy probe) now clear the legacy OpenSSL 1.0 `SSL_OP_ALL` options that Crystal before 1.22.1 gives every `OpenSSL::SSL::Context` (GHSA-7jw4-6xx8-g2r9), so an application built with an older compiler is covered too: Shards only warns about the `crystal:` floor. A TLS 1.2 connection now uses the extended master secret, and a peer that closes without `close_notify` is an error. A server that cannot do secure renegotiation is refused.
- `frappe new` and `frappe setup` now run each dependency's postinstall script themselves, after `shards install --skip-postinstall`, and keep what it writes in the toolchain's `postinstall-cache`, keyed by the dependency's name and version. The first install on a toolchain still builds lexbor's parser (`cc`, `ar` and the network); the next application copies it, about 1.7 s instead of 11 s ([ADR 0010](docs/decisions/0010-corretto.md)).

### Breaking changes

- **sugar_orm:** write a record as JSON only with the columns its json line lists (c389d27)
- **crema:** require a per-start key from the ops socket's key file on every request (bf70314)

### Features

- **core:** configure the Content-Security-Policy per application and response, add nonces, and send HSTS in production (0f5c9e7)
- **frappe:** lint run-time reads of __DIR__ paths and say what a release artifact holds (6b6af0c)
- **frappe:** add setup --no-migrate and say that setup applies migrations (ddfb1a3)

### Fixes

- **frappe:** report a nullable keyword where as NULLABLE_WHERE with its remedy (1235fcd)
- **latte:** start with any number of sites, and remove a site while services are down (ff3bd47)
- **core:** drain serve and work within CARAMEL_SHUTDOWN_TIMEOUT, end streams at the first signal and exit at a second (f296d62)
- **core:** validate role names inside DatabaseRoles, keep passwords out of DO bodies, and refuse elevated existing roles (70f8b99)
- **core:** refuse tenant-prefixed cache keys and channels from untenanted code, and scope Cache.clear (b130868)
- **frappe:** hand out the development session cookie only through a single-use sign-in link (eab3a57)
- **toolchain:** pin Crystal 1.22.1 for its io_uring event loop fixes (933cb94)
- **checks:** plan check all from recorded durations, size lanes by the machine, split frappe-project (c0e3780)
- **core:** stream public files with validators, serve .well-known, and route other hidden paths (fcd2e6f)
- **core:** clear legacy SSL_OP_ALL options on the TLS client contexts Caramel opens (f70d0db)
- **latte:** accept .localhost sites in Latte.app (3a7c2a3)
- **core:** accept CSRF tokens from a clock up to a minute ahead (1d8978a)
- **cold_brew:** give maintenance, schedule blocks and the recorder their own pool connections (a9f9316)
- **checks:** give each crystal spec program its own cache root, and let the planner place them (5bcc87e)
- **cold_brew:** start no schedule block after the scheduler halts (3a4ed8a)
- **checks:** keep each check's application at a fixed root, so its compiles stay warm (abca3dc)
- **frappe:** keep what a dependency's postinstall writes in the toolchain, once per version (074d3b6)
- **checks:** key a check's root by its checkout and lock it while it runs (967fa2a)
- **checks:** keep a run on its lane unless moving saves more than the run itself takes (ade497c)
- **toolchain:** key a spec program's cache root by its directories, not its file arguments (80e8cbd)

## 0.16.0 - 2026-10-15

### Upgrade notes

- `frappe db diff` now keeps an index or foreign key whose name SugarORM did not generate and prints a note, where it dropped every undeclared one. A changed index is built under a temporary `_swap` name, then the old index is dropped and the new one renamed, so a unique index is never missing. `belongs_to` takes `on_delete: :cascade`, `:restrict` or `:set_null` ([ADR 0008](docs/decisions/0008-migrations.md)).
- `frappe migrate` commits each transactional migration with its own journal row instead of one shared transaction, so a failure no longer rolls back the migrations before it. A migration that hits `lock_timeout` rolls back and runs again after 1, 2 and 4 s; a fourth timeout stops `migrate` with `Migrator::LockTimedOut`, which names the migration ([ADR 0008](docs/decisions/0008-migrations.md)).
- `CARAMEL_POOL_SIZE` (1 to 32) and `CARAMEL_POOL_TIMEOUT` (1 to 300 seconds) set the connection pool of every command that opens one, which was fixed at 4 connections and a 5 s checkout wait. An invalid value exits 1 with one line naming it ([ADR 0032](docs/decisions/0032-production.md)).
- Applications can use `BigDecimal`, `BigInt` and `BigRational` in every managed build: the toolchain now bundles GMP 6.3.0, and `frappe build` links it statically. Remove any `@[Link(ldflags: …)]` on `LibGMP` and any vendored `libgmp.a` an application added for this.
- The toolchain changed, so installing this release sets up a new toolchain directory and its first builds start with an empty compiler cache. If you use the editor tools, run `frappe lsp install` again after installing.

### Features

- **core:** read the pool size and checkout timeout from the environment (69d8d1f)

### Fixes

- **sugar_orm:** run each migration in its own transaction and retry lock timeouts (67e4238)
- **sugar_orm:** keep undeclared indexes and keys SugarORM did not name, and declare ON DELETE (6607cc6)
- **sugar_orm:** let a rebuilt unique index's swap converge, avoid swap-name collisions, and correct the :set_null wording (8d551d9)
- **sugar_orm:** never reuse a swap-named index with another definition (b65d20e)
- **frappe:** link GMP in every managed build, so applications can use BigDecimal (0e8e146)

## 0.15.0 - 2026-10-14

### Upgrade notes

- Every database connection now sets `statement_timeout` and `lock_timeout` when it opens, and the client's read timeout follows the statement timeout. `serve`, `work`, `seed`, `lint` and `drift` default to 30 s and 5 s; `migrate` defaults to no statement timeout and 5 s. A statement that ran longer than 30 s now fails with `canceling statement due to statement timeout`; raise `CARAMEL_STATEMENT_TIMEOUT` (whole seconds, 0 to 86400, 0 for none) for a process that needs longer, and `CARAMEL_MIGRATION_STATEMENT_TIMEOUT` or `CARAMEL_MIGRATION_LOCK_TIMEOUT` for `migrate` ([ADR 0032](docs/decisions/0032-production.md)).
- A job whose process dies or loses its connection is failed on its third release instead of being redelivered forever: maintenance records `Caramel::ColdBrew::AbandonedJob` and calls the `on_failed` hooks, and `jobs retry` runs it again. Released runs no longer count against `retry_on` attempts. Run `frappe migrate` once: the framework migration `20260927000006` adds `caramel_jobs.releases` and takes a lock on every `caramel_jobs` partition, so run it while no job is running, or `migrate`'s 5 s lock timeout may refuse it (`CARAMEL_MIGRATION_LOCK_TIMEOUT` raises it) ([ADR 0009](docs/decisions/0009-cold-brew.md)).

### Features

- **core:** set statement and lock timeouts on every database connection (8bc3edf)

### Fixes

- **website:** wait only for the llms.txt an alias version gets (bd76902)
- **cold_brew:** fail a job whose process dies on three of its runs (d8c3e50)

## 0.14.0 - 2026-10-13

### Upgrade notes

- In an application that requires `caramel/sweet_talk`, a `SweetTalk::Refusal` that an action's `handle` does not rescue now answers 422 with its message under `_base`, shaped like a failed contract: `{"errors": {"_base": [message]}}` for JSON clients, `contract_failure_page` for browsers and htmx, and text starting `ERR INVALID:422` for other clients ([ADR 0033](docs/decisions/sweettalk/0033-framework-boundary.md)). A `SweetTalk::Missing` answers 404. Neither is reported to Crema as an error any more. An action that rescues them itself is unchanged, and `SweetTalk::Boundary` still answers 500. Asking an aggregate for its id before `create`, or an event for its subject before it is emitted, now raises `NilAssertionError` instead of `SweetTalk::Missing`.
- A contract field may take a type that includes `Caramel::FieldValue(W)`, such as a SweetTalk value or an aggregate's id: `field quantity : Ordering::Quantity` binds as an `Int32`, and the value's refusal is the field's error ([ADR 0003](docs/decisions/0003-routing-and-ingress.md)). `CARAMEL_FIELD_<NAME>` constants gain a sixth element, the declared type; a macro of your own that destructures exactly five elements must take six.
- `frappe make domain` also writes `.claude/skills/sweettalk/SKILL.md`, a Claude Code skill that lists the SweetTalk rules agents most often break, each linked to its section of the guide, when the application has none; it never replaces an existing one. An application made with 0.13.0 that already has a domain gets it with its next `frappe make domain`, or now, after upgrading, with `mkdir -p .claude/skills/sweettalk && cp lib/caramel/templates/skills/sweettalk/SKILL.md .claude/skills/sweettalk/`. Run the same copy after a later upgrade to refresh it. To point other agents at it, add the line new applications get after `Domain:` in AGENTS.md: `Domain rules: .claude/skills/sweettalk/SKILL.md, which frappe make domain writes`.
- Every page of the guides has a Markdown edition for agents at its address followed by `index.md`, listed in `https://caramelize.dev/docs/X.Y.Z/llms.txt`. `frappe agent-manifest` prints that address on a new `GUIDES:` line after `DOCS:`, so a tool that reads the manifest by line number finds the command lines one line later. Applications made earlier keep their AGENTS.md; to point agents at the Markdown edition, add the line new applications get after the documentation link: `Every page of it in Markdown: https://caramelize.dev/docs/VERSION/llms.txt`.
- SweetTalk stores a state of two or more words as `moves` spells it, and a lifecycle's `state` column has a CHECK constraint, `check_<table>_state_<8 hex digits>`, that admits only the states `moves` declares. 0.13.0 wrote `awaiting_payment` as `awaitingpayment`, so `finds state: :awaiting_payment` missed those rows, and they would break the new constraint.
  - First add a migration that respells them, one `UPDATE <table> SET state = '<state>' WHERE state = '<state without underscores>'` per table and such state, such as `UPDATE ordering_payments SET state = 'awaiting_payment' WHERE state = 'awaitingpayment'`, and migrate.
  - Then `frappe db diff` adds the constraint to every table with a lifecycle as `NOT VALID`, and validates it in the `_concurrently` migration. New rows are checked from the first migration.
  - If an existing row still holds any other text, `frappe migrate` stops and names the constraint, which stays `NOT VALID` until you fix those rows and migrate again.
  - A lifecycle whose constraint name would be longer than PostgreSQL's 63 bytes no longer compiles; the error names it. Give the context or the aggregate a shorter name. `renamed_from:` keeps the old table, and with it the long name, so it does not help here.
- A SweetTalk context can name a rule once with `specification Name, on: Aggregate, where: {…}, means: "…"`: it adds `aggregate.name?`, `Aggregate.all(satisfying: Name)` and `satisfying: Name` on `finds` and `counts` ([ADR 0035](docs/decisions/sweettalk/0035-reads-and-rules.md)). SugarORM gains `Query#where_condition`, which adds a prepared `SugarORM::Condition` in parentheses. Nothing changes until a domain uses them.
- SweetTalk queries can sort, limit and count: `finds verb(args), where: {…}, order: {attribute: :desc}, first: count`, with `where:` optional, and `counts verb(args), where: {…}`. A `finds` with a block narrows the live rows with SugarORM's `where`, `where_null`, `order_by`, `limit` and `offset` for a query `where:` cannot say. A projection declares `finds` and `counts` too, over its own attributes. This is additive: existing queries keep their SQL.
- A `finds` that names an unknown attribute or state, or a list of entities, now fails to compile even when nothing calls it; 0.13.0 waited for the first call. Fix such a query or remove it.
- `__sweettalk_rows` is no longer callable from outside its aggregate. Code that built aggregates from `Rows` queries outside a domain uses a `finds` with a block instead.
- SweetTalk: calling another context's service or module method, as in `Catalogue.price_of(tea)`, now counts as naming `Catalogue::` ([ADR 0036](docs/decisions/sweettalk/0036-strategic-design.md)). A context that does not follow Catalogue may make that call only inside `border Catalogue`; elsewhere it no longer compiles, so move the call into the border, or declare `follows: Catalogue`. In a border the call now draws a dependency edge, so two contexts whose borders call each other no longer compile: let one of them react to the other's events instead.
- SweetTalk: code in a context may name `Caramel::Outbound` or `HTTP::Client` only inside a border with a system outside the program, `border Cards, outside: "the card gateway we charge through" do … end`; elsewhere in a context it no longer compiles, and the error names the context. Move such calls into that border and call it from the context, as in `Cards.charge(…)`. Code outside a context, such as an action or a job, is unchanged. A context can also name its subdomain with `subdomain: :core`, `:supporting` or `:generic`, and list with `publishes` the names other contexts may use; nothing changes until a domain uses them.

### Breaking changes

- **core:** bind SweetTalk values and ids as contract fields (f1ba1c3)
- **sweettalk:** hold each lifecycle state in a PostgreSQL check (53b6511)
- **sweettalk:** sort, limit and count queries, with a block escape and projection queries (67fb310)
- **sweettalk:** publish a language and border outside systems (9118a35)

### Features

- **sweettalk:** answer refusals with 422 and missing aggregates with 404 (57d64b2)
- **website:** publish a Markdown edition of the guides for agents (6efd6bd)
- **frappe:** write a SweetTalk skill with frappe make domain (0b6037f)
- **sweettalk:** name a rule once with specification (3f6ce3a)
- **sweettalk:** mark a context's subdomain (3e68a84)

### Fixes

- **sweettalk:** store a two-word state as moves spells it (ac75117)

## 0.13.0 - 2026-10-12

### Upgrade notes

- A request may send at most 4,096 values and 128 files, and a multipart body's boundaries and part headers now count toward its size; more answers 413. Multipart files are stored only for a route whose contract has an `UploadedFile` field.
- Keyword `where` no longer takes a value that may be nil, such as a `String?` variable: it matched the rows whose column IS NULL whenever the value was nil. The call fails to compile with `…MayBeNil` in the error. Narrow the value first (`if token = contract.token`), or use the new `where_null(:column)` to match NULL. The literal `where(column: nil)` still works.
- `sudo scripts/install-local-integration apply` installs only a bundle that the user who ran `sudo` prepared, and refuses to run as root without `sudo`. The Swift build scripts keep their module cache in a private directory per user; a `CARAMEL_LATTE_SWIFT_CACHE` directory must be yours alone.
- An application can model its domain in SweetTalk, an opt-in language for Domain-Driven Design ([ADR 0030](docs/decisions/sweettalk/0030-scope-and-modules.md), [ADR 0031](docs/decisions/sweettalk/0031-processes.md) and [ADR 0033](docs/decisions/sweettalk/0033-framework-boundary.md)). Nothing changes until it requires `caramel/sweet_talk`. SweetTalk is experimental until an application has run it in production: a minor release may still change the names it stores (its tables and their constraints, its job class names, its channels and its event metadata keys), and that release's upgrade notes will say how to move them. In a multi-tenant application, the domain names its tenant with `tenant App::Account` before its first context, and every context belongs to the tenant unless it says `central: true`.
- Crema has a `domain` span kind, which times SweetTalk's commands, factories and services. A sink or exporter that matches `Caramel::Crema::SpanKind` exhaustively must handle it.
- An application can start a SweetTalk domain with `frappe make domain NAME CONTEXT --means=TEXT`, such as `frappe make domain Shop Ordering --means="choosing teas and checking out"`. It adds `require "caramel/sweet_talk"` and `require "../app/domain/*"` to `config/application.cr`, and writes `app/domain/shop.cr` and `spec/domain/shop_spec.cr`. `frappe make tenancy` names the tenant in each domain in `app/domain/`. Applications generated before this release add the `Lint/UnusedArgument` exclusion for `app/domain/**` to their `.ameba.yml` by hand.

### Breaking changes

- **sugar_orm:** refuse a value that may be nil in keyword where (27f2e4e)

### Features

- **core:** let a proxy group connect to the application socket (44be218)
- **sweettalk:** add SweetTalk, an opt-in language for Domain-Driven Design (5909476)
- **sweettalk:** check value bounds and lengths in PostgreSQL (0a2beed)
- **sweettalk:** lock and upsert rows through SugarORM (b7f2569)
- **sweettalk:** refuse a program that also requires caramel/tenancy (5a6de73)
- **sweettalk:** arm a deadline for another span, and name a length range's real bounds (c9b8b5f)
- **sweettalk:** share a domain between tenants (ADR 0033) (ddbedf3)
- **crema:** time SweetTalk commands as domain spans (a1798b9)
- **sweettalk:** link events and jobs by cause and flow (0d25a98)
- **frappe:** make a SweetTalk domain (8c2ff55)

### Fixes

- **website:** publish only origin's main commit (6f5465e)
- **frappe:** name the artifact with exactly seven commit digits (6830340)
- **core:** bound what a request body can make the server hold (9bb970b)
- **latte:** keep the Swift module cache in a private directory per user (b86bf35)
- **latte:** install only the bundle of the user who ran sudo (32b0758)
- **sweettalk:** let an entity update only its own aggregate's row (9b6c0a7)
- **cold_brew:** refuse a late job alias that another job claims (8e1a133)

## 0.12.0 - 2026-10-11

### Upgrade notes

- Applications can run in production on Linux: `frappe build` writes a static linux/amd64 artifact, `serve` reads public files from `CARAMEL_ROOT`, runs without workers with `--no-workers` and finishes in-flight requests on SIGTERM, `APP jobs unknown` lists queued jobs a binary cannot run and `APP db roles` prints the role script (ADR 0032).
- On SIGTERM, `serve` now finishes in-flight requests for up to 25 s before it exits, and an open server-sent events stream holds it for the whole 25 s. Give a supervisor that stops `serve` at least 30 s.

### Features

- **core:** read public files from CARAMEL_ROOT (e033ab4)
- **core:** serve without Cold Brew workers (ccc98b7)
- **core:** finish in-flight requests on SIGTERM (5049929)
- **crema:** list queued jobs this binary cannot run (bf93952)
- **core:** print the database role script Latte runs (be568d1)
- **frappe:** build the Linux release artifact (d82e70b)

## 0.11.0 - 2026-10-10

### Upgrade notes

- Upgrade Caramel and Frappé together: the schema document `frappe db diff` reads is now version 3, because it carries CHECK constraints.
- SugarORM owns the CHECK constraints named `check_…`. `frappe db diff` drops a `check_…` constraint that no schema declares; any other CHECK constraint stays and is noted. Declare a hand-written `check_…` constraint, or rename it, before you diff.
- Two schemas that name one table no longer compile. Remove the duplicate or give one a different table.
- Run `shards update` so your application takes crystal-db 0.15.0 and crystal-pg 0.31.0.
- After a job is renamed or moved, name its old class with `renamed_from "Old::Name"` in the job. `work` and `migrate` now log a warning naming queued class names that no job claims.

### Features

- **core:** accept bounded array fields in request contracts (aed2c41)
- **sugar_orm:** store any field type through a codec (88e2540)
- **frappe:** make expand fall back to the enclosing macro call (204c9bc)
- **cold_brew:** keep queued jobs across a rename and report stranded class names (a3e0db1)
- **sugar_orm:** declare CHECK constraints in schemas (16bc348)
- **sugar_orm:** lock rows, upsert and version records (405885e)

### Fixes

- **website:** keep every release's guides and refuse a release the site does not name (db2a220)
- **website:** regenerate redirect aliases on every publish (d9fced6)
- **core:** report a repeated control key in the query as a duplicate field (100ee13)
- **sugar_orm:** make codec fields honest about inclusion validation and missing defaults (99089ab)
- **sugar_orm:** refuse two schemas that name one table (a4e194b)

## 0.10.0 - 2026-10-08

### Upgrade notes

- The inspector's request page shows each query as a card instead of a table row: the statement with one clause per line and coloured, and each bind listed beside its `$n`. Pointing at a placeholder or a bind lights up both. Copy SQL and Copy with values write the statement as it ran, as before.

### Features

- **crema:** show each query as a card with its SQL laid out and its binds listed (0bca849)
- **crema:** light up a placeholder and its value together (7de8e5d)

## 0.9.1 - 2026-10-08

### Fixes

- **latte:** let the latte-daemon check run the collector on a free port (b76b1f7)
- **core:** report a missing or unreachable database in one line (f0552b2)
- **frappe:** resolve an error outside a trace in frappe trace (ae30d7d)
- **latte:** start PostgreSQL after a crash left a stale postmaster.pid (96a0a7d)
- **core:** reserve the catalog key finalize (b706350)
- **latte:** replace DNS and proxy processes an earlier toolchain started (c2d9844)

## 0.9.0 - 2026-10-07

### Upgrade notes

- The development toolbar `frappe dev` adds to each page is redesigned: the route, status, time and query count read as separate parts and link to their place on the request's page in the inspector, flags (`error`, `slow`, `repeated queries`) are words, the recent-requests list opens above the bar and closes on Esc or a click outside, a count shows new requests, and it can be minimised to a dot. `` ` `` opens the list, `j` and `k` move through it, and **Copy for an agent** puts the request, its queries with their binds and its backtrace on the clipboard as Markdown.
- The inspector and the toolbar follow the system's light or dark appearance and share a **Theme: auto / light / dark** button's choice, which is kept in `localStorage` for the site. The production ops console follows the system appearance too, with its own button and its own stored choice, because it is served from another origin.
- The inspector's request page shows spans in recorded order, with those inside a view indented and coloured by kind, a time scale, and links from each query to its row. Each query has **Copy SQL** and **Copy with values**, which writes the bind values into the statement as PostgreSQL literals, ready for psql; a query keeps its first 20 binds, and a literal over 2,000 bytes (the value with its quotes) is not kept for copying; those placeholders stay as `$n` and the copy starts with a comment saying so. The Binds column shows values as the copy writes them (`42`, `'acme'`, `NULL`), and a `nil` bind is no longer recorded as `""`. The toolbar's links always land on a section: an empty one says nothing was recorded. Repeated queries are highlighted with their source, and a repeated `SELECT` suggests a preload; an error lists your backtrace frames with editor links.

### Features

- **frappe:** redesign the development toolbar (4645853)
- **frappe:** add light and dark themes to the development toolbar and inspector (c63943b)
- **frappe:** copy a query with its values, link the toolbar to the trace, theme the console (5f6ae00)

### Fixes

- **frappe:** style the development toolbar's link so it reads on the dark badge (a2a6c71)
- **crema:** refuse ops flags that were silently ignored (7765a13)
- **frappe:** copy queries with typed literals, harden the toolbar's keys and copy, guard trace.md (1012d4d)
- **crema:** show a nil bind as NULL on the error page (5f918f2)
- **crema:** copy E-strings correctly, keep every toolbar link on a section, show binds as copied, share one palette (5d56216)
- **crema:** leave a placeholder inside an identifier alone (fb38c3c)
- **crema:** act on the review of the copy follow-ups (30d1368)

## 0.8.0 - 2026-10-06

### Upgrade notes

- Crema, Caramel's observability ([ADR 0027](docs/decisions/0027-crema.md)), traces every routed request. Each response carries `X-Request-ID`, and a valid inbound `traceparent` continues the caller's trace. The application logs one canonical line per request through the `crema` log source, and `serve` and `work` set up logging themselves: JSON in production, text in development and test (`CARAMEL_LOG_FORMAT`, `LOG_LEVEL`). The old `request_id=… error_type=…` error line is gone; the `error` line carries `error_class` and `fingerprint` instead. `Caramel::DevelopmentError.response` now takes a `Caramel::Crema::ErrorReport`.
- Crema times every SQL statement, job, schedule run, outbound call, view render and cache read inside a trace. Statements start with a comment such as `/*action='App%3A%3ABooks%3A%3AShow'*/`; a job continues the trace of the request that enqueued it through the new `caramel_jobs.context` column (a framework migration, so run `frappe migrate`); and each database pool names itself in `application_name`. Cold Brew's worker, maintenance, scheduler and hook error lines are now `error` entries from the `crema` source. `Caramel::Database::Config` has an `application_name`. `SugarORM::Repo` has two private hooks, `observe` and `observe_checkout`, that `caramel/crema/sql` redefines. `dump value` is a development aid.
- `frappe dev` gets an inspector at `/__caramel/dev/inspector`, a toolbar on each page, richer error pages (editor links, the source, the request, queries and Copy as Markdown; set `CARAMEL_EDITOR`) and compile errors that link to the editor. `frappe traces`, `frappe trace REF` and `frappe errors` read what the session kept (`frappe errors` lists only what happened after the newest successful build, so a rebuild clears errors it fixed); MRDP gains the codes `RUNTIME` and `REPEATED_QUERY`. `frappe lint` and new applications' `.ameba.yml` enable `Caramel/Dump`, which reports a leftover `dump`; add it to an existing application's `.ameba.yml` to adopt it. The development gateway's status answers `latest`, and `Latte.app` has an Open inspector item.
- A running application opens an owner-only ops socket ([ADR 0027](docs/decisions/0027-crema.md)): `serve` next to its application socket, `work` only when `CARAMEL_OPS_SOCKET` names a path, `off` to disable. The binary is its own client: `ops status|requests|fibers|metrics|tail|errors|error|traces|trace|debug-token|console`. It serves Prometheus text, a read-only console, in-memory rings of errors (with redacted messages) and of failed, slow and debug traces, and signed debug tokens that record one person's requests. `APP jobs` (stats, failed, show, retry) and `APP db diagnose` (also `frappe db diagnose`) need only the database. `Caramel::CommandLine.with_database` is public for registered commands, and `Crema.command` adds application commands.
- `require "caramel/crema/recorder"` makes an application keep per-minute counts and latency histograms in `caramel_metrics`, read by `APP insights` and the ops console. New applications require it in `config/application.cr`; add the line after `require "caramel"` to adopt it, and run `frappe migrate` (a new framework migration creates the table). It stores aggregates only: route templates and parameterized SQL, never paths, bind values or messages.
- `require "caramel/crema/otlp"` exports traces as OTLP/HTTP JSON to the endpoint `OTEL_EXPORTER_OTLP_ENDPOINT` names, with the usual `OTEL_*` headers, service name and sampler variables ([ADR 0027](docs/decisions/0027-crema.md)). It does nothing without an endpoint. `Caramel::Outbound` calls carry the sampling decision in their `traceparent`.
- Latte's managed PostgreSQL preloads `pg_stat_statements` and `auto_explain` ([ADR 0012](docs/decisions/0012-latte.md)); the next start of an existing cluster restarts it once. Each site's development database gets `pg_stat_statements` in a `caramel_stats` schema, which `frappe db diagnose` reads and `frappe db dump` leaves out. No role is granted `pg_read_all_stats`, so a site's role sees statement text only for its own statements, and utility statements (such as `ALTER ROLE … PASSWORD`) are not tracked. `auto_explain` logs the text and plan of statements that take 250 ms or more to `postgres.log`; application statements carry placeholders, and no bind values are logged. The spec database is unchanged.
- Latte's control API gains version 2 ([ADR 0012](docs/decisions/0012-latte.md)): a site lists its development session's `errors` and `last_error`. Version 1 is still served and unchanged; Frappé, Corretto and Latte.app now ask for version 2, so run `latte stop` once after upgrading so the next command starts the new Latte. Latte.app shows error counts, counts new alerts beside its icon and posts macOS notifications for build failures and new errors; it opens the inspector from a site's menu.
- Latte's proxy writes a per-site access log to the site's log directory, and `frappe logs access [--follow]` prints it ([ADR 0012](docs/decisions/0012-latte.md)). Each line carries the application's `X-Request-Id`. `proxy.log` no longer carries access lines. The daemon restarts the proxy's configuration on its next reconcile, so no action is needed.
- Latte runs a local trace collector on `127.0.0.1:4318` ([ADR 0012](docs/decisions/0012-latte.md)). Point any service at it with `OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4318` and `OTEL_EXPORTER_OTLP_PROTOCOL=http/json`; `frappe dev` sends its application's traces there, and the inspector and `frappe trace REF --md` show what other services did in the same trace under "Across services". If another program holds port 4318, Latte keeps running and `frappe services` shows the collector unavailable.
- `frappe new` writes an `AGENTS.md` that maps the application for coding agents, a `CLAUDE.md` that imports it, and a shorter `README.md`. Existing applications keep their files; copy `AGENTS.md` and `CLAUDE.md` from `templates/application` in the release source to adopt them.
- The `Caramel/ServiceNoun` lint message and description no longer cite the design RFC. The rule is unchanged.
- The release source no longer ships the design RFC, the research notes or the separate testing, views and editor-tools guides. The notes are in [caramel-notes](https://github.com/caramelizedev/caramel-notes), and the guides are on the website.
- An application can be multi-tenant ([ADR 0025](docs/decisions/0025-tenancy.md)). Nothing changes until it runs `frappe make tenancy MODEL`, such as `frappe make tenancy Account`. That command adds the tenant's schema, migration, sign-up page and home page, `require "caramel/tenancy"` in `config/application.cr`, and a `tenant App::Account, by: :slug do … end` block in `config/routes.cr`. Resources generated after it belong to the tenant and live under `/SLUG`; `frappe make resource … --central` makes one every tenant shares. To make an existing populated table tenanted, follow the ADR's "Plugging in on existing data".
- `SugarORM::Catalog::ForeignKey` now holds `columns` and `references_columns` arrays instead of `column` and `references_column`, so a key may span several columns. The schema document an application prints for `frappe db diff` is now version 2: upgrade the application's Caramel and Frappé together.

### Breaking changes

- **sugar_orm:** support multi-column foreign keys (bc8ffb0)

### Features

- **core:** add opt-in multi-tenancy with caramel/tenancy (0d7ea4a)
- **frappe:** add make tenancy and tenant resources (76dfef8)
- **frappe:** give new applications AGENTS.md and a short README (3074d5a)
- **crema:** trace requests with request ids, traceparent and wide log lines (7a271cd)
- **crema:** instrument SQL, jobs, schedules, outbound calls, cache and views (5343a1b)
- **frappe:** add the development inspector, toolbar and richer error pages (fd8090e)
- **crema:** add the ops socket, console and production commands (5c458d7)
- **crema:** add the opt-in Postgres recorder (4ca9978)
- **crema:** add the opt-in OTLP trace exporter (6e05b8c)
- **latte:** collect query statistics in the managed PostgreSQL (7ddbcd8)
- **latte:** show error badges and notifications through control API v2 (938f4fe)
- **latte:** write per-site access logs (ea9d9b0)
- **latte:** collect local traces across sites (8fb4dd8)

### Fixes

- **sugar_orm:** drop undeclared foreign keys before column drops (cf0f186)
- **core:** match only tenant routes in a tenant, even for an empty block (dcbea8f)
- **frappe:** check tenant names' length and refuse a missing anchored file (7384b6d)
- **crema:** act on review findings: no log text, paths or statements in production surfaces (5822a1b)
- **latte:** narrow the collector's rescue and prove the statistics grant is gone (ed9d6af)
- **latte:** answer 400 to a collector body that is not an object (b3dab3d)

## 0.7.1 - 2026-10-02

### Upgrade notes

- A Caramel release that changes only its compiler and Shards launchers (`scripts/crystal`, `scripts/shards`) no longer installs a new managed toolchain. Installing it reuses your toolchain when its pinned tools match, including the one 0.7.0 installed, and writes the release's launchers into it, so compiler caches and editor tools survive the upgrade ([ADR 0001](docs/decisions/0001-toolchain-and-setup.md)).
- `scripts/crystal build` now runs the compiler without garbage collection (`GC_DONT_GC=1`). A warm 22-resource dev build is about 0.7 s faster, and each compile peaks about 125 MiB higher (about 1.35 GB at 22 resources). `run` and `spec` keep the collector, because the programs they start inherit the environment.

### Fixes

- **toolchain:** keep the managed toolchain when only its launchers change (d095022)
- **toolchain:** build without the compiler's garbage collector (f67c5df)

## 0.7.0 - 2026-10-02

### Upgrade notes

- Caramel can translate an application ([ADR 0024](docs/decisions/0024-internationalization.md)). Nothing changes until it runs `frappe make locale CODE`. That command adds `app/locales/en.cr`, `app/locales/CODE.cr` and the `caramel/i18n` lines in `config/application.cr`. Resources generated after it are translated, and `frappe translations` lists the keys each locale still lacks. Resources generated before it keep their English text until you replace it with `t.` calls.
- In an existing application, change `html lang: "en"` in `app/views/layouts/application.cr` to `html lang: Caramel.language`, as new applications have it. For a right-to-left locale, also add `dir: locale.dir`.
- `Caramel::Application::EXPIRED_FORM` is removed; use `Caramel::Wording.expired_form`, which a catalog can translate. Caramel's other messages now come from `Caramel::Wording` and `SugarORM::Wording`, with the same English text as before.
- In a translated application, contract and changeset errors are in the request's locale, in pages and in JSON `errors` alike, and so is the router's 404 body (`caramel.pages.not_found`). A changeset built outside a request, such as in a Cold Brew job, uses the default locale unless the job wraps its work in `Caramel::I18n.with(locale) { … }`.

### Breaking changes

- **core:** move Caramel's messages into Wording hooks (46f8dc4)

### Features

- **core:** add opt-in internationalization with caramel/i18n (6f4b2fd)
- **frappe:** add make locale, translations and translated resources (ad93ca8)

## 0.6.1 - 2026-10-01

### Fixes

- **sugar-orm:** compile each write's query once (5ff1208)
- **core:** compile action egress once instead of once per action (be9b969)

## 0.6.0 - 2026-10-01

### Upgrade notes

- Installing this release creates a new managed toolchain directory because its compiler and
  Shards launchers changed. The first builds start with an empty compiler cache. Editor users
  must run `frappe lsp install` again; rebuilding crystalline can take about 20 minutes.
- Corretto adds Blueprint-shaped `have_html` expectations and content blocks for `render_partial`. Existing matcher calls still work; `render_page` now requires a real doctype. See [testing HTML](docs/testing.md). Lexbor 3.6.4 is a development dependency: existing applications must add it under `development_dependencies` and refresh `shard.lock` before `frappe setup`; generated apps include the pin. Development installs build it with `cc` and `ar` (Apple Command Line Tools on macOS or `build-essential` on Debian/Ubuntu). Production installs omit the parser entirely.
- HTML expectations check numeric leaf values, accept conditional nested class arrays, and join direct text across comments. Unsupported leaf values raise with a `.to_s` remedy. Table rows and cells inside `hx-partial` envelopes use htmx's template parsing context. The [production case inventory](docs/research/corretto-html-testing.md) records the regression coverage and functional authoring exercises.

### Features

- **corretto:** add Blueprint-shaped HTML expectations (8decb18)

### Fixes

- **corretto:** cover production HTML and authoring edge cases (5fd7b51)

## 0.5.1 - 2026-09-30

### Fixes

- **latte:** let only exact matches make a service adoption ambiguous (71c3916)

## 0.5.0 - 2026-09-30

### Upgrade notes

- Routes now bind a JSON object where they answered 415 ([ADR 0003](docs/decisions/0003-routing-and-ingress.md)). Each member must have its field's JSON type, and same-origin `fetch` sends the page's CSRF token as `X-CSRF-Token`. An application that reopened `Caramel::RequestInput` to parse JSON, or `Caramel::Application#handle` to receive a webhook, should delete the reopen: bind JSON through the contract, or declare `ingress body: :raw, limit: 256.kilobytes, csrf: false, authenticate: :signed?` on the webhook's action.
- `Caramel::RequestInput.read(request, max_form_bytes: n)` still works for 1 byte to 64 MiB, and raises `ArgumentError` outside that range. It is deprecated; pass the route's policy instead, as `Caramel::RequestInput.read(request, Caramel::Ingress.new(limit: n))`. A body that is neither a form nor a JSON object now answers 415 with "Expected a URL-encoded form, multipart form or JSON object".
- A custom `Caramel::Router::Dispatcher` must implement `match(request)` and `dispatch(context, match)`. Routers from `Caramel::Router.draw` already do.
- A form's `_method` override into a route whose `ingress` reads the body differently (another body, limit or CSRF setting) answers 405: that route is reached with its real method.
- The router now builds the action before its contract binds, so that an authenticator can run first. An action's own `initialize` therefore also runs for requests that end in a route 404 or a contract failure.
- Specs never received the development `.env` and still do not. Put test-only settings the application reads itself, such as `WEBHOOK_SECRET`, in a committed `.env.test`. `frappe new` now adds one.
- Instead of querying `caramel_jobs`, read a job with `Caramel::ColdBrew.status(id)` and learn of retries and failures with `on_retry_scheduled` and `on_failed` ([ADR 0009](docs/decisions/0009-cold-brew.md)). Jobs run at least once, so a job that calls another service should send it a stable identifier to deduplicate.
- To run workers without a web server, start the application binary with `work`, optionally with `--queues=`, `--concurrency=` and `--no-scheduler`.
- If `frappe dev` in an existing project stops on an asset output conflict, delete the public file it names to republish it from `app/assets`.
- `scripts/crystal`, the compiler launcher, changed, so installing this release sets up a new toolchain directory and its first builds start with an empty compiler cache. If you use the editor tools, run `frappe lsp install` again after installing; rebuilding crystalline takes up to about 20 minutes. In the first editor session afterwards, go to definition into Crystal's standard library can find nothing until you save the file once.
- Each compile now starts with a 1 GB heap, which uses about 250 MB more memory per compiler and saves most of its early garbage collections. Set `GC_INITIAL_HEAP_SIZE` yourself to choose another size.

### Features

- **frappe:** give specs the application's test settings from .env.test (cb7c730)
- **core:** run Cold Brew without HTTP with the work command (e0c83d2)
- **core:** report job status and call hooks after a failure is written (788b26c)
- **core:** let an action declare how its route reads the request (7740df1)
- **core:** send JSON, uploads and raw bodies from Corretto's client (3c8a9c1)
- **frappe:** mark URL resource fields with :url (0283a82)
- **core:** answer errors found after the contract with render_errors (2119c5d)
- **frappe:** generate only the resource actions --only names (ace706e)

### Fixes

- **frappe:** forward bodiless responses through the dev gateway (8a29a35)
- **core:** treat a closed stream as a disconnect, not an error (986c29b)
- **frappe:** record the assets a new project publishes (c918e2f)
- **release:** skip the migration probes when nothing they compile changed (f9cedf9)
- **core:** hold every ingress to the authenticator it names (b1f72b1)
- **checks:** verify the session's compiler and keep the lint proofs strict (8e17b8b)
- **frappe:** load the saved row in a request spec only when a check reads it (f82fe02)
- **core:** refuse a subtype ingress that drops its parent's authenticator (9fcafe0)
- **frappe:** run frappe dev's build for commands over the same sources (831971c)
- **corretto:** keep each worker's spec binary while its inputs are unchanged (58135a2)
- **corretto:** build spec binaries while the application migrates (b4f4fae)
- **core:** let crystal tool expand read the work command's options (e10b6dc)
- **core:** let frappe expand parse the work command's options again (551b9dc)
- **frappe:** make the dev build's semantic phase its Tier-1 type check (93365c6)
- **toolchain:** start the compiler with a 1 GB heap (e7d8ee6)
- **toolchain:** skip scripts/crystal's metadata rewrite when nothing changed (7b54d5a)
- **toolchain:** give each checkout program its own compiler cache root (ccaa191)

## 0.4.3 - 2026-09-29

### Fixes

- **frappe:** trim the dev loop's fixed waits (bf92bd3)
- **frappe:** build one-shot commands with the dev build's define (949f9e2)
- **corretto:** compile each worker from a stable entry file (87a508d)

## 0.4.2 - 2026-09-29

### Upgrade notes

- Caramel now pins Crystal 1.21.1, which fixes `Socket#connect` on macOS 26.7 and later and closes `HTTP::Server` request-smuggling and request-body decompression issues. Installing this release sets up a new toolchain directory, so its first builds start with an empty compiler cache.
- If you use the editor tools, run `frappe lsp install` again after installing: crystalline rebuilds against the new compiler, which takes up to about 20 minutes. In the first editor session afterwards, go to definition into Crystal's standard library can find nothing until you save the file once.
- New applications declare `crystal: ">= 1.21.1"` in `shard.yml`.

### Fixes

- **installations:** build a release's parts side by side (9ce40a9)
- **toolchain:** pin Crystal 1.21.1 for its macOS socket and HTTP server fixes (24f984f)

## 0.4.1 - 2026-09-29

### Fixes

- **release:** run the two migration probes side by side (061ec9a)

## 0.4.0 - 2026-09-28

### Upgrade notes

- `redirect_external` now refuses URLs with credentials (`https://user:pass@host/`) or whitespace, and `Caramel::Outbound` now refuses backslashes: both follow `Caramel::ExternalURL`, which `cs.validate_url(:field)` also applies when saving.
- A frappe older than 0.3.0 installs releases without their linter. If one installed this release, run the same `frappe installations install` command again to build it; `frappe doctor` names that command.

### Features

- **frappe:** build releases with their own script and finish installs that lack a linter (9e876d9)
- **frappe:** declare unique resource fields with :unique (fb7403f)
- **core:** share one external URL rule with cs.validate_url (951087f)

## 0.3.0 - 2026-09-28

### Upgrade notes

- Nothing in a 0.2.0 application has to change. To adopt the layout `frappe new` now generates, pass it the page: `ApplicationAction#layout` calls `Views::Layouts::Application.new(page, csrf_token).to_s`, and `app/views/layouts/application.cr` takes `(@page : Caramel::Page, @csrf_token : String)`, titles the document with `@page.title` and writes the body with `raw @page.html`.

### Features

- **frappe:** build the linter when installing a release (ae4c575)
- **core:** give layouts the page body as trusted HTML (68dda7e)
- **core:** build small fragments inline with markup (962db90)
- **core:** redirect to other sites deliberately with redirect_external (687c270)
- **frappe:** mark resource fields the server sets with :server (1b4392d)

## 0.2.0 - 2026-09-28

### Upgrade notes

- Views are Blueprint classes ([ADR 0004](docs/decisions/0004-egress.md)). ECR views, `Caramel::View.render`/`embed`, `view "..."` and `scripts/check views` are removed without a deprecation release; the only ECR applications were demos. To port an application:
  - rewrite each `app/views/**/*.html.ecr` as a class in `app/views/**/*.cr`: `app/views/<dir>/<name>.cr` defines `App::Views::<Dir>::<Name> < App::ApplicationView`, with typed inputs in `initialize` and markup in `private def blueprint`;
  - add `app/views/application_view.cr` (`abstract class App::ApplicationView < Caramel::View`, including `App::Paths`), as `frappe new` generates it;
  - in `config/application.cr`, require `../app/views/application_view` and then `../app/views/**` before the actions;
  - replace `view("x", a: b)` with `Views::X.new(b)`, for example `page "Books", Views::Books::Index.new(records)`, and the layout call in `ApplicationAction#layout` with `Views::Layouts::Application.new(page.title, Caramel::HTML::Safe.new(page.body), csrf_token).to_s`;
  - pass `csrf_token` to views that render forms;
  - in `.ameba.yml`, glob `app/**/*.cr` and exclude `app/views/**/*.cr` from `Lint/DebugCalls`.

### Breaking changes

- **core:** views are Blueprint classes (62b658d)

### Features

- **core:** add RFC-0008 byte sizes and Time#at_midnight (d8849ec)

### Fixes

- **latte:** adopt a postmaster another toolchain's build started (c327e36)
- **release:** read released framework migrations through a relative require (60cd6d3)
- **release:** refuse when the released tree cannot be extracted (dcdf2a7)

## 0.1.0 - 2026-09-28

### Features

- verify and document the isolated Caramel toolchain (17b3e3c)
- add Crystal runtime and PostgreSQL Bookshelf reference (93eb38f)
- add Latte managed services and native macOS controls (0fe4225)
- add typed models and browser form inputs (de32e39)
- add resumable private toolchain installer (72cc093)
- add Frappé project setup and typed resource generation (d59a914)
- add supervised development builds and local browser refresh (08e84be)
- add development exception pages and live project status (84f3aee)
- add Caramel Core routing, contracts and hypermedia (0488689)
- stream responses and adopt RFC-0008 action ergonomics (1ef1f46)
- **orm:** add SugarORM with derived, linted migrations and remove Caramel::Model (b47a9f1)
- **cold-brew,corretto:** add PostgreSQL jobs, PubSub and cache, and the Corretto test harness (8701c36)
- **latte:** watch with kqueue, type-check before building, clone branches with APFS and release guards on signals (13e1181)
- **frappe:** drive the CLI from one command table and add check, agent-manifest, db branch and expand (0a0a600)
- **latte,frappe:** find the toolchain through the checkout's .caramel-toolchain (6eae808)
- **installer:** default the toolchain root and record it for the checkout (0711fe5)
- **frappe:** put frappe and latte on PATH when registering a checkout (a5baa14)
- **latte,frappe:** start Latte on demand and stop it with latte stop (190be9b)
- **latte:** add an opt-in login item with latte service install (1bb41af)
- adopt the RFC-0008 rule set, with frappe lint and frappe format (ADR 0017) (2d1ca25)
- version the release and the Frappé–Latte contracts (ADR 0016) (2ba457c)
- generated apps depend on Caramel as a shard, with a one-call main (ADR 0016) (03a34e5)
- install tagged releases, run the newest Latte, and cut releases with scripts/release (ADR 0016) (d1673eb)

### Fixes

- record generated application edit-loop baselines (b5d8c2f)
- retire old development apps without blocking new builds (f4af078)
- **latte:** serve .localhost sites and never install Caddy CA trust (e8b8ef3)
- **core:** keep focus and island state across morphs (0268f72)
- **latte:** stop the daemon cleanly and tolerate Caddy restarts in checks (9389351)
- **cold-brew:** bound the security-definer partition functions (a2d2142)
- **latte:** let the port relay accept launchd's listening sockets (c7fd9d9)
- **frappe:** migrate new projects and report pending migrations once (76447d2)
- **latte:** say latte stop leaves services as they were (e11eaa8)
- **installer:** rerun the recorded toolchain when no root is given (cf7f5d6)
- **latte:** detach before loading the registry (1419cae)
- **installer:** validate the recorded pointer before reusing its toolchain (c0ff474)
- **frappe:** require the installed-releases reader where Latte starts (cf45846)
- close the ADR 0016 and 0017 audit findings (a4bc807)
