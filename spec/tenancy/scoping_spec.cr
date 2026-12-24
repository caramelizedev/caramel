require "./support/app"

private alias Tenancy = Caramel::Tenancy
private alias Book = TenancySpec::Book
private alias Author = TenancySpec::Author

# Acme and Globex, with one book each.
private def two_tenants : {TenancySpec::Account, TenancySpec::Account}
  acme = TenancySpec.account("acme")
  globex = TenancySpec.account("globex")
  TenancySpec.book(acme, TenancySpec.author(acme), "Acme Atlas", "111")
  TenancySpec.book(globex, TenancySpec.author(globex), "Globex Guide", "222")
  {acme, globex}
end

# A record of *account*'s, loaded outside every tenant.
private def foreign_book(account : TenancySpec::Account) : Book
  Tenancy.without { Book.query.where(account_id: account.id).first! }
end

# Upserts a book of *author*'s in the bound tenant.
private def upsert_book(isbn : String, title : String, author : Author)
  SugarORM::Repo.insert(
    TenancySpec::BookUpsert.new(isbn: isbn, title: title, author_id: author.id))
end

describe "A tenanted schema" do
  it "queries only the bound tenant's rows" do
    acme, _ = two_tenants
    Tenancy.with(acme) { Book.query.to_a.map(&.title) }.should eq(["Acme Atlas"])
  end

  it "counts and finds only the bound tenant's rows" do
    acme, globex = two_tenants
    other = foreign_book(globex)
    Tenancy.with(acme) do
      Book.query.count.should eq(1)
      Book.query.where(isbn: "222").exists?.should be_false
      Book.query.find(other.id).should be_nil
    end
  end

  it "keeps the scope through chained conditions" do
    acme, _ = two_tenants
    titles = Tenancy.with(acme) { Book.query.where("title <> ?", "").limit(5).to_a }
    titles.map(&.title).should eq(["Acme Atlas"])
  end

  it "deletes only the bound tenant's rows" do
    acme, _ = two_tenants
    Tenancy.with(acme) { Book.query.delete_all }.should eq(1)
    Tenancy.without { Book.query.to_a.map(&.title) }.should eq(["Globex Guide"])
  end

  it "updates only the bound tenant's rows" do
    acme, _ = two_tenants
    Tenancy.with(acme) { Book.query.update_all(title: "Renamed") }.should eq(1)
    titles = Tenancy.without { Book.query.to_a.map(&.title).sort! }
    titles.should eq(["Globex Guide", "Renamed"])
  end

  it "keeps parents by their children within the bound tenant" do
    acme, globex = two_tenants
    shared = TenancySpec::Shelf.create!(name: "Shared")
    foreign = TenancySpec::Shelf.create!(name: "Foreign")
    TenancySpec.book(acme, TenancySpec.author(acme), "Acme Shelved", shelf: shared)
    TenancySpec.book(globex, TenancySpec.author(globex), "Globex Shelved", shelf: foreign)
    Tenancy.with(acme) do
      shelves = TenancySpec::Shelf.query.order_by(:name)
      shelves.where(books: Book.query).to_a.map(&.name).should eq(["Shared"])
      shelves.where(books: Book.query.where(title: "Globex Shelved")).to_a.should be_empty
      shelves.where(books: not(Book.query)).to_a.map(&.name).should eq(["Foreign"])
    end
  end

  it "keeps tenanted parents by tenanted children, both in the bound tenant" do
    acme, _ = two_tenants
    TenancySpec.author(acme, "Idle")
    Tenancy.with(acme) do
      authors = Author.query.order_by(:name)
      authors.where(books: Book.query).to_a.map(&.name).should eq(["Ann"])
      authors.where(books: not(Book.query)).to_a.map(&.name).should eq(["Idle"])
      authors.where(books: Book.query.where(title: "Globex Guide")).to_a.should be_empty
      sql = authors.where(books: Book.query).to_sql
      sql.should contain(%(FROM "books" WHERE "books"."author_id" = "authors"."id"))
    end
  end

  it "keeps the scope outside an or" do
    acme, _ = two_tenants
    titles = Tenancy.with(acme) do
      Book.query.where(isbn: "111").or(Book.query.where(isbn: "222")).to_a.map(&.title)
    end
    titles.should eq(["Acme Atlas"])
  end

  it "preloads an association within the bound tenant" do
    acme, _ = two_tenants
    Tenancy.with(acme) do
      book = Book.query.preload(:author).first!
      book.author.account_id.should eq(acme.id)
      authors = Author.query.preload(:books).to_a
      authors.flat_map(&.books.map(&.title)).should eq(["Acme Atlas"])
    end
  end

  it "joins a parent inside the bound tenant, and keeps the scope on both tables" do
    acme, _ = two_tenants
    TenancySpec.book(acme, TenancySpec.author(acme, "Zed"), "Acme Second", "333")
    Tenancy.with(acme) do
      zeds = Author.query.where(name: "Zed")
      Book.query.joins(:author, zeds).to_a.map(&.title).should eq(["Acme Second"])
      by_author = Book.query.joins(:author).order_by_joined(:author, :name, :desc)
      by_author.to_a.map(&.title).should eq(["Acme Second", "Acme Atlas"])
      by_author.binds.should eq([acme.id, acme.id])
    end
    Tenancy.without { Book.query.joins(:author).count }.should eq(3)
  end

  it "preloads the tenant itself" do
    acme, _ = two_tenants
    book = Tenancy.with(acme) { Book.query.preload(:account).first! }
    book.account.slug.should eq("acme")
  end

  it "preloads only the bound tenant's children of a shared row" do
    acme, globex = two_tenants
    shelf = TenancySpec::Shelf.create!(name: "Classics")
    TenancySpec.book(acme, TenancySpec.author(acme), "Acme Shelved", shelf: shelf)
    TenancySpec.book(globex, TenancySpec.author(globex), "Globex Shelved", shelf: shelf)
    shelved = Tenancy.with(acme) { TenancySpec::Shelf.query.preload(:books).first! }
    shelved.books.map(&.title).should eq(["Acme Shelved"])
  end

  it "preloads a shared row's children through a query within the bound tenant" do
    acme, globex = two_tenants
    shelf = TenancySpec::Shelf.create!(name: "Classics")
    TenancySpec.book(acme, TenancySpec.author(acme), "Acme Shelved", shelf: shelf)
    TenancySpec.book(acme, TenancySpec.author(acme), "Acme Second", shelf: shelf)
    TenancySpec.book(globex, TenancySpec.author(globex), "Globex Shelved", shelf: shelf)
    titled = Book.query.where(title: not("Acme Second")).order_by(:title, :desc)
    shelved = Tenancy.with(acme) { TenancySpec::Shelf.query.preload(:books, titled).first! }
    shelved.books.map(&.title).should eq(["Acme Shelved"])
    either = Book.query.where("title = ? OR title = ?", "Globex Shelved", "Acme Second")
    shelved = Tenancy.with(acme) { TenancySpec::Shelf.query.preload(:books, either).first! }
    shelved.books.map(&.title).should eq(["Acme Second"])
  end

  it "preloads a shared row's reference to another tenant's row as nil" do
    acme, globex = two_tenants
    TenancySpec::Shelf.create!(name: "Picks", pick_id: foreign_book(globex).id)
    shelf = Tenancy.with(acme) { TenancySpec::Shelf.query.preload(:pick).first! }
    shelf.pick.should be_nil
  end

  it "stamps a new row with the bound tenant" do
    acme, _ = two_tenants
    author = Tenancy.with(acme) { Author.query.first! }
    TenancySpec.book(acme, author, "Second Atlas").account_id.should eq(acme.id)
  end

  it "refuses to update another tenant's record" do
    acme, globex = two_tenants
    other = foreign_book(globex)
    changeset = Tenancy.with(acme) { other.update(title: "Taken") }
    changeset.saved?.should be_false
    changeset.errors.should eq({"_base" => [SugarORM::Wording.record_gone]})
  end

  it "refuses to delete another tenant's record" do
    acme, globex = two_tenants
    other = foreign_book(globex)
    Tenancy.with(acme) { other.delete }.should be_false
    Tenancy.without { Book.query.count }.should eq(2)
  end

  it "raises outside every tenant" do
    two_tenants
    expect_raises(SugarORM::Tenancy::Missing,
      "TenancySpec::Book is tenanted, but no tenant is bound") do
      Book.query.to_a
    end
  end

  it "reaches every tenant's rows inside without" do
    two_tenants
    Tenancy.without { Book.query.count }.should eq(2)
  end

  it "refuses to create a row inside without" do
    two_tenants
    expect_raises(SugarORM::Tenancy::Missing, "A new TenancySpec::Author row needs a tenant") do
      Tenancy.without { Author.create(name: "Nobody") }
    end
  end
end

describe "A unique index of a tenanted schema" do
  it "allows the same value in two tenants" do
    acme, globex = two_tenants
    shared = TenancySpec.book(globex, TenancySpec.author(globex), "Globex Atlas", "111")
    shared.isbn.should eq(Tenancy.with(acme) { Book.query.first!.isbn })
  end

  it "reports a duplicate within one tenant on its field" do
    acme, _ = two_tenants
    author = TenancySpec.author(acme)
    duplicate = Tenancy.with(acme) do
      Book.create(title: "Copy", isbn: "111", author_id: author.id)
    end
    duplicate.errors.should eq({"isbn" => [SugarORM::Wording.taken]})
  end
end

describe "An upsert of a tenanted schema" do
  it "keeps one row per tenant and key, and retitles only the caller's own" do
    acme, globex = two_tenants
    ann = TenancySpec.author(acme)
    gus = TenancySpec.author(globex)
    mine = Tenancy.with(acme) { upsert_book("1", "Acme One", ann) }
    theirs = Tenancy.with(globex) { upsert_book("1", "Globex One", gus) }
    mine.record.id.should_not eq(theirs.record.id)
    Tenancy.without { Book.query.where(isbn: "1").count }.should eq(2)

    again = Tenancy.with(acme) { upsert_book("1", "Acme Two", ann) }
    again.record.id.should eq(mine.record.id)
    again.record.title.should eq("Acme Two")
    Tenancy.without { Book.query.find!(theirs.record.id).title }.should eq("Globex One")
    Tenancy.without { Book.query.where(isbn: "1").count }.should eq(2)
  end

  it "upserts many changesets in the bound tenant and stamps the new rows" do
    acme, _ = two_tenants
    author = Tenancy.with(acme) { Author.query.first! }
    Tenancy.with(acme) do
      SugarORM::Repo.insert_all([
        TenancySpec::BookUpsert.new(isbn: "111", title: "Acme Atlas 2", author_id: author.id),
        TenancySpec::BookUpsert.new(isbn: "444", title: "Acme Annex", author_id: author.id),
      ]).should be_true
      Book.query.order_by(:isbn).to_a.map(&.title).should eq(["Acme Atlas 2", "Acme Annex"])
    end
    Tenancy.without { Book.query.where(isbn: "222").first!.title }.should eq("Globex Guide")
    Tenancy.without { Book.query.where(isbn: "444").first!.account_id }.should eq(acme.id)
  end
end

describe "A locking query of a tenanted schema" do
  it "cannot lock another tenant's row" do
    acme, globex = two_tenants
    other = foreign_book(globex)
    Tenancy.with(acme) { Book.query.lock.find(other.id) }.should be_nil
    Tenancy.with(globex) { Book.query.lock.find(other.id) }.should_not be_nil
  end

  it "puts the tenant predicate before FOR UPDATE" do
    acme, _ = two_tenants
    sql = Tenancy.with(acme) { Book.query.lock.to_sql }
    sql.should contain(%("account_id" = $1))
    sql.index!(%("account_id")).should be < sql.index!("FOR UPDATE")
  end
end

describe "A foreign key between tenanted schemas" do
  it "refuses a changeset that references another tenant's row, as if the row were gone" do
    acme, globex = two_tenants
    stranger = TenancySpec.author(globex, "Stranger")
    SugarORM::Repo.transaction do
      changeset = Tenancy.with(acme) do
        Book.create(title: "Cross", isbn: "333", author_id: stranger.id)
      end
      changeset.saved?.should be_false
      changeset.errors["author_id"].should eq(["does not exist"])
    end
  end

  it "maps another tenant's row in an upsert changeset too, but raises from insert_all" do
    acme, globex = two_tenants
    stranger = TenancySpec.author(globex, "Stranger")
    SugarORM::Repo.transaction do
      upserted = Tenancy.with(acme) { upsert_book("333", "Cross", stranger) }
      upserted.errors["author_id"].should eq(["does not exist"])
    end
    expect_raises(SugarORM::ForeignKeyViolation, "fk_books_author_id") do
      SugarORM::Repo.transaction do
        Tenancy.with(acme) do
          SugarORM::Repo.insert_all([
            TenancySpec::BookUpsert.new(isbn: "333", title: "Cross", author_id: stranger.id),
          ])
        end
      end
    end
  end

  it "refuses raw SQL that references another tenant's row" do
    acme, globex = two_tenants
    stranger = TenancySpec.author(globex, "Stranger")
    insert = "INSERT INTO books (account_id, title, isbn, author_id) VALUES ($1, $2, $3, $4)"
    expect_raises(SugarORM::ForeignKeyViolation, "fk_books_author_id") do
      SugarORM::Repo.transaction do
        SugarORM.sql_exec(insert, acme.id, "Cross", "333", stranger.id)
      end
    end
  end
end

describe "A partial unique index of a tenanted schema" do
  it "holds within each tenant, among the rows its predicate keeps" do
    acme, globex = two_tenants
    Tenancy.with(acme) { TenancySpec::Coupon.create!(code: "SPRING") }
    Tenancy.with(globex) { TenancySpec::Coupon.create!(code: "SPRING") }
    Tenancy.with(acme) do
      taken = TenancySpec::Coupon.create(code: "SPRING")
      taken.errors["code"].should eq(["has already been taken"])
      TenancySpec::Coupon.create!(code: "SPRING", retired_at: Time.utc)
      TenancySpec::Coupon.query.count.should eq(2)
    end
    index = TenancySpec::Coupon.__sugar_table.indexes.find!(&.where)
    index.columns.should eq(["code", "account_id"])
  end
end

describe "Containment on a tenanted schema" do
  it "finds only the bound tenant's rows, through a GIN index that holds no tenant column" do
    acme, globex = two_tenants
    refund = JSON.parse(%({"kind": "refund", "tags": ["late"]}))
    Tenancy.with(globex) { TenancySpec::Event.create!(payload: refund) }
    Tenancy.with(acme) do
      TenancySpec::Event.create!(payload: refund)
      TenancySpec::Event.create!(payload: JSON.parse(%({"kind": "sale"})))
      refunds = TenancySpec::Event.query.where(payload: containing({kind: "refund"}))
      refunds.count.should eq(1)
      refunds.first!.account_id.should eq(acme.id)
    end
    Tenancy.without do
      every = TenancySpec::Event.query.where(payload: containing({kind: "refund"}))
      every.count.should eq(2)
      # The tenant's condition may read the tenant's own index; containment alone reads GIN.
      SugarORM::Repo.transaction do
        SugarORM.sql_exec("SET LOCAL enable_seqscan = off")
        plan = SugarORM::Repo.query_all("EXPLAIN #{every.to_sql}", every.binds, &.read(String))
        plan.join("\n").should contain("Bitmap Index Scan on index_events_on_payload")
      end
    end
    index = TenancySpec::Event.__sugar_table.indexes.find!(&.gin)
    index.columns.should eq(["payload"])
  end
end

describe "A page by a field of a tenanted schema" do
  it "reads only the bound tenant's rows, past the cursor" do
    acme, globex = two_tenants
    Tenancy.with(globex) { %w[Zac Zeb].each { |name| TenancySpec::Author.create!(name: name) } }
    Tenancy.with(acme) do
      %w[Zia Zed Zoe].each { |name| TenancySpec::Author.create!(name: name) }
      authors = TenancySpec::Author.query.where(name: starting_with("Z"))
      first = authors.page(2, by: :name)
      first.records.map(&.name).should eq(%w[Zed Zia])
      rest = authors.page(2, by: :name, after: first.after)
      rest.records.map(&.name).should eq(%w[Zoe])
      rest.after.should be_nil

      # The statement a page runs, led by the tenant's condition, reads the tenant's index.
      name, id = first.after.not_nil!
      same = TenancySpec::Author.query.where("(authors.name, authors.id) > (?, ?)", name, id)
        .order_by(:name).order_by(:id).limit(3)
      SugarORM::Repo.transaction do
        SugarORM.sql_exec("SET LOCAL enable_seqscan = off")
        plan = SugarORM::Repo.query_all("EXPLAIN #{same.to_sql}", same.binds, &.read(String))
        plan.join("\n").should contain("index_authors_on_account_id_and_name_and_id")
      end
    end
  end
end
