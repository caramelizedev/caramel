require "spec"
require "random/secure"
require "../../../src/caramel/tenancy"
require "../../../src/caramel/i18n"

Caramel.locale "en", {home: {title: "Home"}}
Caramel.locale "fr", {home: {title: "Accueil"}}
Caramel.locales default: "en", prefix: true

# Only scripts/check integration supplies these URLs for its newly owned cluster.
private def owned_url(variable : String) : String
  ENV[variable]? || raise "Run scripts/check integration; no #{variable} provided"
end

# A multi-tenant application (ADR 0025) on a scratch database of its own.
# Each example runs in a transaction that is rolled back afterwards.
module TenancySpec
  ADMIN_URL   = owned_url("CARAMEL_OWNED_ADMIN_URL")
  OWNER_URL   = owned_url("CARAMEL_OWNED_SPEC_URL")
  RUNTIME_URL = owned_url("CARAMEL_OWNED_MODEL_RUNTIME_URL")
  NAME        = "caramel_tenancy_#{Random::Secure.hex(6)}"
  # What Caramel::CommandLine reads of an application.
  TITLE      = "Tenancy"
  MIGRATIONS = Caramel::ColdBrew::MIGRATIONS

  def self.seed(db : DB::Database) : Nil
  end

  struct Account < SugarORM::Schema
    schema "accounts" do
      field id : UUID, primary: true
      field name : String
      field slug : String
      index :slug, unique: true
    end
  end

  struct Author < SugarORM::Schema
    schema "authors" do
      field id : UUID, primary: true
      tenant account : Account
      field name : String
      has_many books : Book
      # The tenant column first serves a page by name within the tenant.
      index :account_id, :name, :id
    end
  end

  struct Book < SugarORM::Schema
    schema "books" do
      field id : UUID, primary: true
      tenant account : Account
      field title : String
      field isbn : String
      belongs_to author : Author
      belongs_to shelf : Shelf?
      index :isbn, unique: true
    end
  end

  # A code is unique among its tenant's coupons that are not retired.
  struct Coupon < SugarORM::Schema
    schema "coupons" do
      field id : UUID, primary: true
      tenant account : Account
      field code : String
      field retired_at : Time?
      index :code, unique: true, where: "retired_at IS NULL"
    end
  end

  # A tenant's events, found by what their payload contains. The GIN index holds no tenant
  # column: PostgreSQL combines it with the tenant's own index.
  struct Event < SugarORM::Schema
    schema "events" do
      field id : UUID, primary: true
      tenant account : Account
      field payload : JSON::Any, codec: SugarORM::JSONB(JSON::Any)
      index :payload, gin: true
    end
  end

  # Shared by every tenant; its books and its pick are tenanted.
  struct Shelf < SugarORM::Schema
    schema "shelves" do
      field id : UUID, primary: true
      field name : String
      belongs_to pick : Book?
      has_many books : Book
    end
  end

  # What Record saw: the slug of the tenant it ran in, if any.
  struct Run < SugarORM::Schema
    schema "tenancy_runs" do
      field id : UUID, primary: true
      field slug : String?
    end
  end

  class AccountChangeset < SugarORM::Changeset(Account)
    param name : String
    param slug : String

    def validate(cs)
      cs.validate_tenant_slug(:slug)
    end
  end

  # Writes a book once per tenant and ISBN; a second write retitles it.
  class BookUpsert < SugarORM::Changeset(Book)
    param isbn : String
    param title : String
    param author_id : UUID
    upsert on: :isbn, update: [:title]
  end

  # Records the tenant it runs in.
  struct Record < Caramel::ColdBrew::Job
    def perform
      Run.create!(slug: Caramel::Tenancy.current?.try(&.slug))
    end
  end

  abstract struct Action < Caramel::Action
    Caramel.resource_paths :books, :book
  end

  # A tenant page every caller in the tenant sees; the scoping examples need
  # no membership.
  abstract struct Open < Action
    ingress open: true
  end

  # A tenant page for its members: the X-Member header names the slug the
  # caller belongs to, standing in for an application's membership table.
  abstract struct Member < Action
    ingress authenticate: :member?

    private def member? : Bool
      request.headers["X-Member"]? == tenant.slug
    end
  end

  # Which tenant, if any, a central request sees.
  struct Home < Action
    contract do
    end

    def handle(contract : Contract)
      bound = Caramel::Tenancy.current?.try(&.slug) || "none"
      Caramel::Response.new(200, "tenant: #{bound}")
    end
  end

  struct Health < Action
    contract do
    end

    def handle(contract : Contract)
      Caramel::Response.new(200, "ok")
    end
  end

  struct Dashboard < Open
    contract do
    end

    def handle(contract : Contract)
      Caramel::Response.new(200, "#{tenant.slug} #{books_path}")
    end
  end

  struct Settings < Member
    contract do
    end

    def handle(contract : Contract)
      Caramel::Response.new(200, "settings of #{tenant.slug}")
    end
  end

  struct Books < Open
    contract do
    end

    def handle(contract : Contract)
      titles = Book.query.order_by(:title).to_a.map(&.title)
      Caramel::Response.new(200, titles.join(", "))
    end
  end

  struct Shown < Open
    contract do
      field id : UUID
    end

    def handle(contract : Contract)
      book = Book.query.find(contract.id) || return not_found
      Caramel::Response.new(200, book.title)
    end
  end

  struct Streamed < Open
    contract do
    end

    def handle(contract : Contract)
      stream("text/plain; charset=utf-8") do |io|
        io << tenant.slug << ' ' << Book.query.count
      end
    end
  end

  struct Renamed < Open
    contract do
      field id : UUID
      field title : String
    end

    def handle(contract : Contract)
      book = Book.query.find(contract.id) || return not_found
      Caramel::Response.new(200, book.update!(title: contract.title).title)
    end
  end

  # The language switcher's links to French and English, central and in a
  # tenant alike.
  struct Language < Open
    contract do
    end

    def handle(contract : Contract)
      french = switch_locale_path(Caramel::Locale::Fr)
      Caramel::Response.new(200, "#{french} #{switch_locale_path(Caramel::Locale::En)}")
    end
  end

  Caramel::Router.draw do
    get "/", Home
    get "/health", Health
    get "/switcher", Language
    tenant TenancySpec::Account, by: :slug do
      get "/", Dashboard
      get "/settings", Settings
      get "/books", Books
      get "/books/:id", Shown
      patch "/books/:id", Renamed
      get "/books-stream", Streamed
      get "/language", Language
    end
  end

  HOST   = "tenancy.caramel"
  ORIGIN = "https://#{HOST}"
  CSRF   = Caramel::CSRF.new("s" * 64, ORIGIN)
  APP    = Caramel::Application.new(AppRouter.new, CSRF)

  @@owner : DB::Database? = nil
  @@runtime : DB::Database? = nil

  def self.url(base : String) : String
    base.sub("/caramel_spec?", "/#{NAME}?")
  end

  # The scratch database, owned by the spec role and migrated from the
  # declared schemas. The runtime role gets only CONNECT, schema USAGE and
  # DML, like a Latte runtime role.
  def self.owner : DB::Database
    @@owner ||= begin
      admin = Caramel::Database.open(ADMIN_URL, 1)
      begin
        admin.exec(%(CREATE DATABASE "#{NAME}" OWNER caramel_spec))
        admin.exec(%(REVOKE CONNECT, TEMPORARY ON DATABASE "#{NAME}" FROM PUBLIC))
        admin.exec(%(GRANT CONNECT ON DATABASE "#{NAME}" TO caramel_spec, caramel_model_spec))
      ensure
        admin.close
      end
      owner = Caramel::Database.open(url(OWNER_URL), 2)
      owner.exec("REVOKE ALL ON SCHEMA public FROM PUBLIC")
      owner.exec("GRANT USAGE ON SCHEMA public TO caramel_model_spec")
      owner.exec("ALTER DEFAULT PRIVILEGES IN SCHEMA public " \
                 "GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO caramel_model_spec")
      owner.exec("ALTER DEFAULT PRIVILEGES IN SCHEMA public " \
                 "GRANT USAGE, SELECT ON SEQUENCES TO caramel_model_spec")
      SugarORM::Migrator.new(owner, Caramel::ColdBrew::MIGRATIONS + [schemas]).migrate
      owner
    end
  end

  def self.runtime : DB::Database
    @@runtime ||= Caramel::Database.open(url(RUNTIME_URL), 4)
  end

  def self.drop : Nil
    return unless @@owner
    @@runtime.try(&.close)
    @@owner.try(&.close)
    admin = Caramel::Database.open(ADMIN_URL, 1)
    admin.exec(%(DROP DATABASE IF EXISTS "#{NAME}" WITH (FORCE)))
    admin.close
  end

  # The migration that creates every declared table.
  private def self.schemas : SugarORM::Migration
    tables = SugarORM::Catalog.declared
    plan = SugarORM::Differ.diff(tables, [] of SugarORM::Catalog::Table)
    statements = SugarORM::DDL.statements(plan.transactional)
    SugarORM::Migration.new(20261003000000_i64, "create_tenancy", statements)
  end

  # A new tenant named after *slug*.
  def self.account(slug : String) : Account
    Account.create!(name: slug.capitalize, slug: slug)
  end

  def self.author(account : Account, name : String = "Ann") : Author
    Caramel::Tenancy.with(account) { Author.create!(name: name) }
  end

  # A new book of *author*'s, in *account*, on *shelf* when given.
  def self.book(account : Account,
                author : Author,
                title : String,
                isbn : String = Random::Secure.hex(4),
                shelf : Shelf? = nil) : Book
    Caramel::Tenancy.with(account) do
      Book.create!(title: title, isbn: isbn, author_id: author.id, shelf_id: shelf.try(&.id))
    end
  end

  # A GET of *path*; *member* names the tenant slug the caller belongs to.
  def self.get(path : String, member : String? = nil) : Caramel::Response
    headers = HTTP::Headers{"Host" => HOST}
    headers["X-Member"] = member if member
    APP.handle(HTTP::Request.new("GET", path, headers))
  end

  # A CSRF-protected form post of *body* to *path*.
  def self.post(path : String, body : String) : Caramel::Response
    token = CSRF.issue
    headers = HTTP::Headers{
      "Host"         => HOST,
      "Origin"       => ORIGIN,
      "Content-Type" => "application/x-www-form-urlencoded",
      "Cookie"       => "#{Caramel::CSRF::COOKIE_NAME}=#{token}",
    }
    APP.handle(HTTP::Request.new("POST", path, headers, "_csrf=#{token}&#{body}"))
  end

  # What the server writes for a GET of *path*, streamed bodies included.
  def self.served(path : String) : String
    output = IO::Memory.new
    response = HTTP::Server::Response.new(output)
    request = HTTP::Request.new("GET", path, HTTP::Headers{"Host" => HOST})
    APP.call(HTTP::Server::Context.new(request, response))
    response.close
    output.to_s
  end

  # Runs every due job on the example's connection, inside its transaction.
  def self.drain : Int32
    SugarORM::Repo.connection { |connection| Caramel::ColdBrew.drain_queue!(connection) }
  end

  # What the block writes to STDOUT.
  def self.printed(&) : String
    reader, writer = IO.pipe
    saved = IO::FileDescriptor.new(LibC.dup(STDOUT.fd))
    STDOUT.flush
    STDOUT.reopen(writer)
    begin
      yield
      STDOUT.flush
    ensure
      STDOUT.reopen(saved)
      saved.close
      writer.close
    end
    reader.gets_to_end
  end
end

# Saves STDOUT's descriptor while TenancySpec.printed captures it.
lib LibC
  fun dup(fd : Int) : Int
end

Spec.before_suite do
  TenancySpec.owner
  SugarORM::Repo.database = TenancySpec.runtime
end

Spec.around_each do |example|
  SugarORM::Repo.transaction do
    example.run
    SugarORM::Repo.rollback
  end
end

Spec.after_suite { TenancySpec.drop }
