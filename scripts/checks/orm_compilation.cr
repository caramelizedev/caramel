require "./support/harness"

# Each misuse of the SugarORM DSL must fail to compile at the user's line with
# a remediation. Schema and changeset declaration errors name the exact line
# with `-->` (Crystal reports class-body macro errors on the class line).
cases = {
  "compile_valid"           => nil,
  "compile_usage_examples"  => nil,
  "compile_uuid_valid"      => nil,
  "compile_param_int64_key" => [
    "compile_param_int64_key.cr:11:9",
    "param 'id' names Fixture's Int64 primary key, which the database assigns.",
    "Remediation: remove `param id`, or key Fixture by UUID so a changeset may supply it.",
  ],
  "compile_fk_param_mismatch" => [
    "compile_fk_param_mismatch.cr:17:9",
    "param 'team_id : Int64' does not match Player field 'team_id : UUID'.",
    "Remediation: declare `param team_id : UUID`.",
  ],
  "compile_usage_n_plus_one" => [
    "compile_usage_n_plus_one.cr:5:35",
    "undefined method 'each' for Team::UsersNotLoaded",
    "Association 'users' of Team was not preloaded",
    ".preload(:users)",
  ],
  "compile_n_plus_one" => [
    "compile_n_plus_one.cr:4:",
    "undefined method 'each' for Team::UsersNotLoaded",
    "Association 'users' of Team was not preloaded",
    "Remediation: add .preload(:users) to the query that loaded this Team",
  ],
  "compile_unknown_preload" => [
    "compile_unknown_preload.cr:3:",
    "Team::QueryOf(NamedTuple())#preload",
    "Team::QueryOf::PreloadOwner, Team::QueryOf::PreloadProfile " \
    "or Team::QueryOf::PreloadUsers, not Symbol",
  ],
  "compile_preload_parent_query" => [
    "compile_preload_parent_query.cr:3:",
    "to be Team::QueryOf::PreloadProfile or Team::QueryOf::PreloadUsers, not Symbol",
  ],
  "compile_preload_query_wrong_schema" => [
    "compile_preload_query_wrong_schema.cr:3:",
    "preload(association : PreloadUsers, query : ::SugarORM::Query(User, NamedTuple()))",
  ],
  "compile_preload_query_preloaded" => [
    "compile_preload_query_preloaded.cr:3:",
    "preload(association : PreloadUsers, query : ::SugarORM::Query(User, NamedTuple()))",
  ],
  "compile_unknown_where_field" => [
    "compile_unknown_where_field.cr:3:",
    "no parameter named 'title'",
    "Overloads are:",
    "name : ::String | Array(::String)",
  ],
  "compile_update_all_unknown_field" => [
    "compile_update_all_unknown_field.cr:3:",
    "no overload matches 'Team::QueryOf(NamedTuple())#update_all', title: String",
  ],
  "compile_update_all_key" => [
    "compile_update_all_key.cr:3:",
    "no overload matches 'Team::QueryOf(NamedTuple())#update_all', id: Int64",
  ],
  "compile_update_all_wrong_type" => [
    "compile_update_all_wrong_type.cr:3:",
    "no overload matches 'Team::QueryOf(NamedTuple())#update_all', seats: String",
    "seats : ::Int32 | ::SugarORM::Unset",
  ],
  "compile_update_all_enum_wrong_type" => [
    "compile_update_all_enum_wrong_type.cr:17:12",
    "no overload matches 'Page::QueryOf(NamedTuple())#update_all', stage: String",
    "stage : ::Page::SugarTypeStage | ::SugarORM::Unset",
  ],
  "compile_update_all_nil" => [
    "compile_update_all_nil.cr:3:",
    "no overload matches 'Team::QueryOf(NamedTuple())#update_all', name: Nil",
  ],
  "compile_or_other_schema" => [
    "compile_or_other_schema.cr:3:",
    "expected argument #1 to 'Team::QueryOf(NamedTuple())#or' to be " \
    "SugarORM::Query(Team, NamedTuple()), not User::QueryOf(NamedTuple())",
  ],
  "compile_or_preloaded" => [
    "compile_or_preloaded.cr:3:",
    "expected argument #1 to 'Team::QueryOf(NamedTuple())#or' to be " \
    "SugarORM::Query(Team, NamedTuple()), not Team::QueryOf(NamedTuple(users:",
  ],
  "compile_wrong_where_type" => [
    "compile_wrong_where_type.cr:3:",
    "no overload matches 'Team::QueryOf(NamedTuple()).where', seats: String",
    "seats : ::Int32 | Array(::Int32) | Range(::Int32, ::Int32)",
  ],
  "compile_where_may_be_nil" => [
    "compile_where_may_be_nil.cr:4:43",
    "undefined method 'to_a' for Team::BillingEmailMayBeNil",
    "got a value that may be nil, and nil matches the rows whose billing_email IS NULL",
    "Remediation: pass a value that is never nil, or write where(billing_email: nil)",
  ],
  "compile_where_not_may_be_nil" => [
    "compile_where_not_may_be_nil.cr:4:",
    "undefined method 'to_a' for Team::BillingEmailMayBeNil",
    "and nil would match the rows whose billing_email IS NOT NULL",
    "Remediation: pass a value that is never nil, or write where(billing_email: not(nil))",
  ],
  "compile_where_word_type" => [
    "compile_where_word_type.cr:3:",
    "no overload matches 'Team::QueryOf(NamedTuple()).where'",
    "archived: SugarORM::Over(Bool)",
  ],
  "compile_where_text_on_int" => [
    "compile_where_text_on_int.cr:3:",
    "seats: SugarORM::Text",
  ],
  "compile_where_not_nil_not_nullable" => [
    "compile_where_not_nil_not_nullable.cr:3:",
    "name: SugarORM::Not(Nil)",
  ],
  "compile_where_parent_wrong_schema" => [
    "compile_where_parent_wrong_schema.cr:3:",
    "owner: Team::QueryOf(NamedTuple())",
  ],
  "compile_where_child_wrong_schema" => [
    "compile_where_child_wrong_schema.cr:3:",
    "users: Profile::QueryOf(NamedTuple())",
  ],
  "compile_where_child_preloaded" => [
    "compile_where_child_preloaded.cr:3:12",
    "users: User::QueryOf(NamedTuple(team: SugarORM::BelongsTo(User, Team, Team, Int64)))",
    "users : ::SugarORM::Query(User, ::NamedTuple())",
  ],
  "compile_unknown_order" => [
    "compile_unknown_order.cr:3:44",
    "expected argument #1 to 'Team::QueryOf(NamedTuple())#order_by' " \
    "to match a member of enum Team::Field",
    "Options are: :id, :name, :seats",
  ],
  "compile_param_not_field" => [
    "compile_param_not_field.cr:4:9",
    "param 'nickname' is not a field of Team",
    "Remediation: rename the param to one of these fields",
  ],
  "compile_param_wrong_type" => [
    "compile_param_wrong_type.cr:4:9",
    "param 'seats : String' does not match Team field 'seats : Int32'",
    "Remediation: declare `param seats : Int32`",
  ],
  "compile_unknown_changeset_keyword" => [
    "compile_unknown_changeset_keyword.cr:4:",
    "no parameter named 'name'",
    "Team::UpdateChangeset.new(record : ::Team, *, seats : ::Int32",
  ],
  "compile_unknown_facade_keyword" => [
    "compile_unknown_facade_keyword.cr:3:",
    "no overload matches 'Team#update', name: String",
    "Team#update(*, seats : ::Int32",
  ],
  "compile_unsupported_type" => [
    "compile_unsupported_type.cr:6:11",
    "Unsupported type `Array(String)` for field 'tags'",
    "Remediation: declare `field tags : String` (or another supported type), " \
    "or store the type through a codec: `field tags : Array(String), codec: SomeCodec`.",
  ],
  "compile_index_where_semicolon" => [
    "compile_index_where_semicolon.cr:7:5",
    "index where: takes one SQL condition without ';', like `where: \"deleted_at IS NULL\"`.",
  ],
  "compile_index_where_long_table" => [
    "compile_index_where_long_table.cr:8:5",
    "A partial index needs a table name of at most 30 bytes, so its name fits PostgreSQL's 63 " \
    "with `index_<table>_on_` and `_where_<digest>`; 'customer_subscription_line_items' has 32.",
    "Remediation: shorten the table name, or drop where: from this index.",
  ],
  "compile_index_unknown_option" => [
    "compile_index_unknown_option.cr:7:5",
    "Unknown index option 'using'.",
    "Remediation: an index takes `unique: true`, `where: \"SQL condition\"` and `gin: true`.",
  ],
  "compile_upsert_partial_index" => [
    "compile_upsert_partial_index.cr:15:3",
    "Login has no unique index on email.",
    "(a partial one, with `where:`, is no upsert target).",
  ],
  "compile_enum_flags" => [
    "compile_enum_flags.cr:12:11",
    "Field 'perks' is the @[Flags] enum Perk, whose value can be several members at once.",
    "Remediation: store one member per field, or write a codec for the flags.",
  ],
  "compile_enum_default" => [
    "compile_enum_default.cr:11:11",
    "Enum field 'stage' takes no default.",
    "Remediation: set the member in a changeset.",
  ],
  "compile_enum_where_wrong_enum" => [
    "compile_enum_where_wrong_enum.cr:20:13",
    "no overload matches 'Page::QueryOf(NamedTuple()).where', stage: Colour",
    "stage : ::Page::SugarTypeStage | ::SugarORM::Unset",
  ],
  "compile_enum_words_unknown_member" => [
    "compile_enum_words_unknown_member.cr:11:5",
    "words: on field 'stage' names held, which is not a member of Stage.",
    "Remediation: name a member as its word would be, one of draft, on_hold.",
  ],
  "compile_enum_words_duplicate" => [
    "compile_enum_words_duplicate.cr:11:5",
    "Enum field 'stage' stores the word draft for more than one member of Stage.",
    "Remediation: give one of them another word with `words: {draft: \"...\"}`.",
  ],
  "compile_enum_words_bad_word" => [
    "compile_enum_words_bad_word.cr:11:5",
    "words: on field 'stage' gives on_hold the word \"on hold\", which is not a string of " \
    "letters, digits and underscores that starts with a letter.",
    "Remediation: write a word like \"on_hold\".",
  ],
  "compile_enum_words_not_enum" => [
    "compile_enum_words_not_enum.cr:6:5",
    "Field 'stage' is not an enum, so it takes no words:.",
    "Remediation: remove words:, which pins the stored word of an enum member.",
  ],
  "compile_codec_default" => [
    "compile_codec_default.cr:20:11",
    "Field 'price' has codec: PlainCodec, so it takes no default.",
    "Remediation: set the value in a changeset.",
  ],
  "compile_codec_where_range" => [
    "compile_codec_where_range.cr:24:15",
    "no overload matches 'Priced::QueryOf(NamedTuple()).where', price: Range(Int32, Int32)",
    "price : ::Priced::SugarTypePrice | ::SugarORM::Unset",
  ],
  "compile_orderable_codec_range" => nil,
  "compile_orderable_codec_array" => [
    "compile_orderable_codec_array.cr:10:13",
    "no overload matches 'Task::QueryOf(NamedTuple()).where', due_on: Array(SugarORM::Date)",
    "due_on : ::Task::SugarTypeDueOn | Range(::Task::SugarTypeDueOn, ::Task::SugarTypeDueOn)",
  ],
  "compile_orderable_codec_range_type" => [
    "compile_orderable_codec_range_type.cr:10:13",
    "no overload matches 'Task::QueryOf(NamedTuple()).where', due_on: Range(Int32, Int32)",
    "due_on : ::Task::SugarTypeDueOn | Range(::Task::SugarTypeDueOn, ::Task::SugarTypeDueOn)",
  ],
  "compile_codec_not_orderable" => [
    "compile_codec_not_orderable.cr:27:13",
    "no overload matches 'Task::QueryOf(NamedTuple()).where', due_on: Range(SugarORM::Date, Nil)",
    "due_on : ::Task::SugarTypeDueOn | ::SugarORM::Unset",
  ],
  "compile_codec_defined_late" => [
    "compile_codec_defined_late.cr:27:13",
    "no overload matches 'Task::QueryOf(NamedTuple()).where', due_on: Range(SugarORM::Date, Nil)",
    "due_on : ::Task::SugarTypeDueOn | ::SugarORM::Unset",
  ],
  "compile_non_literal_default" => [
    "compile_non_literal_default.cr:6:11",
    "Default `Time.utc.year` for field 'year : Int32' " \
    "is not a compile-time Int32 literal",
    "Remediation: write a literal default",
  ],
  "compile_missing_primary_key" => [
    "compile_missing_primary_key.cr:4:10",
    "Keyless has no primary key",
    "Remediation: add `field id : UUID, primary: true`",
  ],
  "compile_duplicate_table" => [
    "compile_duplicate_table.cr:10:10",
    "Blend declares the table \"teas\", which Tea already declares.",
    "Remediation: give one of them another table name",
  ],
  "compile_belongs_to_option" => [
    "compile_belongs_to_option.cr:12:",
    "Unknown belongs_to option 'dependent'.",
    "belongs_to takes only on_delete: :cascade, :restrict or :set_null; " \
    "its column is `team_id`",
  ],
  "compile_on_delete_value" => [
    "compile_on_delete_value.cr:12:",
    "belongs_to team: on_delete: takes :cascade, :restrict or :set_null, not `:destroy`.",
  ],
  "compile_on_delete_set_null" => [
    "compile_on_delete_set_null.cr:12:",
    "belongs_to team: on_delete: :set_null needs a nilable reference",
  ],
  "compile_check_shape" => [
    "compile_check_shape.cr:7:",
    "check expects column ranges or one named SQL expression, " \
    "like `check stock: 0..`, `check quantity: 1..10` " \
    "or `check :dates, \"starts_at < ends_at\"`.",
  ],
  "compile_check_range" => [
    "compile_check_range.cr:7:",
    "check seats: takes an inclusive range of integer literals, like `0..`, `..10` or `1..10`.",
  ],
  "compile_check_empty" => [
    "compile_check_empty.cr:7:",
    "check seats: 10..1 is empty.",
    "Remediation: put the lower bound first.",
  ],
  "compile_check_field_type" => [
    "compile_check_field_type.cr:7:",
    "check name: needs an Int32 or Int64 field, but 'name' is String.",
    "Remediation: use a named SQL expression, like `check :name_rule, \"…\"`.",
  ],
  "compile_check_unknown_column" => [
    "compile_check_unknown_column.cr:7:",
    "check references 'beds', which is not a column of Room.",
    "Columns: id, seats",
  ],
  "compile_check_duplicate" => [
    "compile_check_duplicate.cr:8:",
    "Room declares the check check_rooms_seats twice.",
    "Remediation: give each check its own name; a range check is named after its column.",
  ],
  "compile_check_semicolon" => [
    "compile_check_semicolon.cr:7:",
    "check :limit: takes one SQL expression without ';'.",
  ],
  "compile_check_name_too_long" => [
    "compile_check_name_too_long.cr:7:",
    "The check name check_conference_room_reservations_maximum_attendees_allowed_per_window " \
    "is longer than PostgreSQL's 63-byte limit.",
    "Remediation: shorten the check's name or the table name.",
  ],
  "compile_version_type" => [
    "compile_version_type.cr:6:",
    "The version field 'lock_version' must be a non-nilable Int32 or Int64 " \
    "without a default; it starts at 0.",
    "Remediation: declare `field lock_version : Int32, version: true`.",
  ],
  "compile_version_default" => [
    "compile_version_default.cr:6:",
    "The version field 'lock_version' must be a non-nilable Int32 or Int64 " \
    "without a default; it starts at 0.",
  ],
  "compile_version_twice" => [
    "compile_version_twice.cr:7:",
    "Counter already has the version field 'lock_version'.",
    "Remediation: keep a single `version: true` field.",
  ],
  "compile_containing_codec" => [
    "compile_containing_codec.cr:10:16",
    "no overload matches 'Deadline::QueryOf(NamedTuple())#where', due_on: SugarORM::Contains",
  ],
  "compile_containing_text_field" => [
    "compile_containing_text_field.cr:3:12",
    "no overload matches 'Team::QueryOf(NamedTuple())#where', name: SugarORM::Contains",
  ],
  "compile_index_gin_not_jsonb" => [
    "compile_index_gin_not_jsonb.cr:7:5",
    "index gin: true takes one column whose codec is CONTAINABLE",
  ],
  "compile_index_gin_two_columns" => [
    "compile_index_gin_two_columns.cr:12:5",
    "index gin: true takes one column whose codec is CONTAINABLE",
  ],
  "compile_containing_record" => [
    "compile_containing_record.cr:14:47",
    "expected argument #1 to 'containing' to be Array(T), Hash(K, V), JSON::Any or " \
    "NamedTuple(T), not Payload",
  ],
  "compile_containing_unknown_key" => [
    "compile_containing_unknown_key.cr:14:57",
    "where(payload: containing(…)) names the key 'knd', which Payload has not. " \
    "Remediation: name one of its keys: kind, tags",
  ],
  "compile_containing_value_kind" => [
    "compile_containing_value_kind.cr:17:79",
    "where(payload: containing(…)) gives 'retries' String, a JSON string, " \
    "where Payload's retries is Int32.",
  ],
  "compile_index_gin_unique" => [
    "compile_index_gin_unique.cr:11:5",
    "Remediation: write `index :payload, gin: true` for a jsonb field, or drop gin:.",
  ],
  "compile_page_by_nullable" => [
    "compile_page_by_nullable.cr:3:12",
    "no overload matches 'Team::QueryOf(NamedTuple())#page' with types Int32, by: Symbol",
    "by : ::Team::PageByName",
  ],
  "compile_page_by_cursor_type" => [
    "compile_page_by_cursor_type.cr:3:12",
    "after: Tuple(Int32, Int64)",
    "after : ::Tuple(::String, ::User::PrimaryKey) | ::Nil = nil",
  ],
  "compile_page_by_unordered_codec" => [
    "compile_page_by_unordered_codec.cr:14:13",
    "no overload matches 'Panel::QueryOf(NamedTuple())#page' with types Int32, by: Symbol",
  ],
  "compile_lock_positional_wait" => [
    "compile_lock_positional_wait.cr:3:12",
    "wrong number of arguments for 'Team::QueryOf(NamedTuple())#lock' (given 2, expected 0..1)",
  ],
  "compile_foreign_key_constraint_not_reference" => [
    "compile_foreign_key_constraint_not_reference.cr:8:31",
    "expected argument #1 to 'User::Signup#foreign_key_constraint' to match a member of " \
    "enum User::Signup::BelongsToParam.",
    "Options are: :team_id",
  ],
  "compile_foreign_key_constraint_not_param" => [
    "compile_foreign_key_constraint_not_param.cr:15:31",
    "expected argument #1 to 'Seat::Assign#foreign_key_constraint' to match a member of " \
    "enum Seat::Assign::BelongsToParam.",
    "Options are: :team_id",
  ],
  "compile_foreign_key_constraint_no_reference" => [
    "compile_foreign_key_constraint_no_reference.cr:7:8",
    "undefined method 'foreign_key_constraint' for User::Rename",
  ],
  "compile_foreign_key_constraint_no_message" => [
    "compile_foreign_key_constraint_no_message.cr:8:8",
    "wrong number of arguments for 'User::Signup#foreign_key_constraint' (given 1, expected 2)",
  ],
  "compile_upsert_shape" => [
    "compile_upsert_shape.cr:5:",
    "upsert expects `upsert on: :column`, or `upsert on: [:a, :b]` " \
    "for a multi-column unique index, optionally with `update: [:field, …]`.",
  ],
  "compile_upsert_unknown_index" => [
    "compile_upsert_unknown_index.cr:5:",
    "Team has no unique index on seats.",
    "Unique indexes: name",
    "Remediation: add `index :seats, unique: true` to Team's schema block",
  ],
  "compile_upsert_update_target" => [
    "compile_upsert_update_target.cr:5:",
    "upsert cannot update 'name', which its conflict target matches.",
    "Remediation: remove :name from update:.",
  ],
  "compile_upsert_update_version" => [
    "compile_upsert_update_version.cr:15:",
    "upsert cannot update 'lock_version', Sale's version field; an upsert increments it.",
    "Remediation: remove :lock_version from update:.",
  ],
  "compile_upsert_not_param" => [
    "compile_upsert_not_param.cr:5:",
    "upsert names 'seats', which is not a param of Team::Upsert.",
    "Remediation: add `param seats : Int32` to Team::Upsert.",
  ],
  "compile_upsert_twice" => [
    "compile_upsert_twice.cr:6:",
    "Team::Upsert declares upsert twice.",
    "Remediation: keep one `upsert`.",
  ],
  "compile_json_missing" => [
    "Team has no `json` line, so it cannot be written as JSON.",
    "Remediation: add `json :id, …` to the schema block of Team",
  ],
  "compile_json_unknown_column" => [
    "compile_json_unknown_column.cr:7:",
    "json lists 'title', which is not a column of Team.",
    "Columns: id, name",
  ],
  "compile_json_twice" => [
    "compile_json_twice.cr:8:",
    "Team declares json twice.",
  ],
  "compile_joins_has_many" => [
    "compile_joins_has_many.cr:3:",
    "expected argument #1 to 'Team::QueryOf(NamedTuple())#joins' to match a member of enum",
    "Options are: :owner",
  ],
  "compile_order_by_joined_unknown_field" => [
    "compile_order_by_joined_unknown_field.cr:3:",
    "to 'User::QueryOf(NamedTuple())#order_by_joined' to match a member of enum",
    "field : Team::Field",
  ],
  "compile_band_symbol_unknown" => [
    "compile_band_symbol_unknown.cr:3:",
    "seats: Symbol",
  ],
  "compile_band_unknown_field" => [
    "compile_band_unknown_field.cr:7:5",
    "band references 'stoc', which is not a column of Shelf",
  ],
  "compile_band_not_numeric" => [
    "compile_band_not_numeric.cr:8:5",
    "band label: needs an Int32, Int64 or Float64 field, but 'label' is String.",
  ],
  "compile_band_not_range" => [
    "compile_band_not_range.cr:7:5",
    "band stock: many takes a range literal, like `many: 1..3`.",
  ],
  "compile_band_overlap" => [
    "compile_band_overlap.cr:7:5",
    "band stock: few and many overlap.",
  ],
}
sources = cases.keys.map { |name| "spec/fixtures/sugar_orm/#{name}.cr" }
results = Caramel::Checks.type_check(sources)
cases.each_with_index do |(name, required), index|
  result = results[index]
  output = "#{name}\n#{result.stdout}#{result.stderr}"
  Caramel::Checks.fail("#{name}\ncompiler timed out") if result.timed_out?
  if required
    Caramel::Checks.fail(output) if result.success?
    required.each do |text|
      next if result.stderr.includes?(text)
      Caramel::Checks.fail("missing #{text.inspect} in #{output}")
    end
  else
    Caramel::Checks.fail(output) unless result.success?
  end
  puts "PASS: #{name}"
end
