require "json"

module SugarORM
  # A pure, immutable row type. Declare its table once:
  #
  #     struct Team < SugarORM::Schema
  #       schema "teams" do
  #         field id : UUID, primary: true
  #         field name : String
  #         field seats : Int32 = 5
  #         timestamps
  #         has_many users : User
  #       end
  #
  #       scope larger_than(seats : Int32) { where("seats > ?", seats) }
  #     end
  #
  # `schema` generates getters, `with`, `from_row`, JSON of the columns its
  # `json` line lists, the `Team::Field` enum, `Team::Query`, association
  # sentinels, the catalog table and the facade (`create`, `update`, `delete`).
  abstract struct Schema
    macro inherited
      macro finished
        \{% unless @type.abstract? || @type.has_constant?(:SUGAR_TABLE) %}
          \{% raise "#{@type} inherits SugarORM::Schema but never declares its table.\n" +
                    "Remediation: add `schema \"table_name\" do ... end` " +
                    "with at least `field id : UUID, primary: true` to #{@type}." %}
        \{% end %}
      end
    end

    {% for name in %w(field timestamps belongs_to has_many has_one index drop_column
                     check tenant json band) %}
      # :nodoc:
      macro {{ name.id }}(*arguments, **options)
        \{% raise "`{{ name.id }}` belongs inside the schema block.\n" +
                  "Remediation: move it into `schema \"table\" do ... end` of #{@type}." %}
      end
    {% end %}

    # A record is written as JSON only with the columns its schema's `json` line lists.
    def to_json(json : ::JSON::Builder) : Nil
      {% raise "#{@type} has no `json` line, so it cannot be written as JSON.\n" +
               "Remediation: add `json :id, …` to the schema block of #{@type}, " +
               "listing the columns a client may read." %}
    end

    macro schema(table, &block)
      {% table_at = "\n  --> #{table.filename.id}:" +
                    "#{table.line_number}:#{table.column_number}" %}
      {% unless table.is_a?(StringLiteral) && table =~ /\A[a-z][a-z0-9_]*\z/ %}
        {% problem = "schema expects the table name " +
                     "as a lowercase snake_case string literal.\n" +
                     "Remediation: write it like `schema \"teams\" do ... end`." %}
        {% table.raise problem + table_at %}
      {% end %}
      {% if @type.has_constant?(:SUGAR_TABLE) %}
        {% problem = "#{@type} declares `schema` twice.\n" +
                     "Remediation: keep a single " +
                     "`schema \"#{table.id}\" do ... end` block." %}
        {% table.raise problem + table_at %}
      {% end %}
      {% unless @type.abstract? %}
        {% for other in ::SugarORM::Schema.all_subclasses %}
          {% if other != @type && !other.abstract? && other.has_constant?(:SUGAR_TABLE) &&
                  other.constant(:SUGAR_TABLE) == table %}
            {% problem = "#{@type} declares the table \"#{table.id}\", " +
                         "which #{other} already declares.\n" +
                         "Remediation: give one of them another table name, " +
                         "or keep a single schema for \"#{table.id}\"." %}
            {% table.raise problem + table_at %}
          {% end %}
        {% end %}
      {% end %}
      {% unless block %}
        {% problem = "schema needs a block.\n" +
                     "Remediation: write `schema #{table} do\n" +
                     "  field id : UUID, primary: true\nend`." %}
        {% table.raise problem + table_at %}
      {% end %}
      {% statements = [block.body] %}
      {% if block.body.is_a?(Expressions) %}
        {% statements = block.body.expressions %}
      {% elsif block.body.is_a?(Nop) %}
        {% statements = [] of Nil %}
      {% end %}
      {% sql_types = {
           "String"  => "text",
           "Int32"   => "integer",
           "Int64"   => "bigint",
           "Bool"    => "boolean",
           "Float64" => "double precision",
           "Time"    => "timestamp with time zone",
           "UUID"    => "uuid",
         } %}
      {% reserved = %w(
           db with update update! delete query create create! from_row to_json record
           class hash dup inspect to_s initialize self end def if unless while until
           case when in of out do then else elsif begin rescue ensure return yield
           nil true false and or not typeof sizeof alias struct module enum lib fun
           macro include extend require abstract private protected super previous_def
         ) %}
      {% holds_only = "Remediation: a schema block holds only " +
                      "field, timestamps, belongs_to, has_many, has_one, " +
                      "index, drop_column, check, band, tenant and json declarations." %}
      {% owner = @type.name(generic_args: false).stringify.split("::").last %}
      {% owner_key = owner.underscore + "_id" %}
      {% columns = [] of Nil %}
      {% associations = [] of Nil %}
      {% indexes = [] of Nil %}
      {% explicit_indexes = [] of Nil %}
      {% json_line = nil %}
      {% check_declarations = [] of Nil %}
      {% band_declarations = [] of Nil %}
      {% enum_codecs = [] of Nil %}
      {% foreign_keys = [] of Nil %}
      {% drops = [] of Nil %}
      {% primary = [] of Nil %}
      {% versions = [] of Nil %}
      {% timestamps = [] of Nil %}
      {% tenants = [] of Nil %}

      {% for statement in statements %}
        {% statement_at = "\n  --> #{statement.filename.id}:" +
                          "#{statement.line_number}:#{statement.column_number}" %}
        {% plain = statement.is_a?(Call) && statement.receiver.is_a?(Nop) %}
        {% unless plain && statement.block.is_a?(Nop) %}
          {% problem = "Unknown schema declaration `#{statement}`.\n" + holds_only %}
          {% statement.raise problem + statement_at %}
        {% end %}
        {% kind = statement.name.stringify %}
        {% named = statement.named_args.is_a?(Nop) ? [] of Nil : statement.named_args %}

        {% if kind == "field" %}
          {% declaration = statement.args[0] %}
          {% unless statement.args.size == 1 && declaration.is_a?(TypeDeclaration) %}
            {% problem = "field expects `field name : Type`.\n" +
                         "Remediation: write it like `field seats : Int32 = 5`, " +
                         "optionally with `primary: true` or `renamed_from: :old_name`." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% declaration_at = "\n  --> #{declaration.filename.id}:" +
                              "#{declaration.line_number}:#{declaration.column_number}" %}
          {% name = declaration.var.stringify %}
          {% options = {} of Nil => Nil %}
          {% for argument in named %}
            {% known = %w(primary renamed_from codec version words) %}
            {% unless known.includes?(argument.name.stringify) %}
              {% problem = "Unknown field option '#{argument.name}' " +
                           "on field '#{name.id}'.\n" +
                           "Remediation: fields accept only `primary: true`, " +
                           "`renamed_from: :old_name`, `codec: Codec`, `version: true` " +
                           "and, on an enum field, `words: {member: \"word\"}`." %}
              {% statement.raise problem + statement_at %}
            {% end %}
            {% options[argument.name.stringify] = argument.value %}
          {% end %}
          {% type = declaration.type %}
          {% codec = options["codec"] %}
          {% nullable = false %}
          {% scalar = nil %}
          {% written = nil %}
          {% if type.is_a?(Union) %}
            {% members = type.types.map(&.stringify.gsub(/\A::/, "")) %}
            {% others = type.types.reject { |member| member.stringify =~ /\A(::)?Nil\z/ } %}
            {% if members.size == 2 && others.size == 1 %}
              {% nullable = true %}
              {% written = others[0] %}
              {% scalar = others[0].stringify.gsub(/\A::/, "") %}
            {% end %}
          {% elsif type.is_a?(Path) || (codec && type.is_a?(Generic)) %}
            {% written = type %}
            {% scalar = type.stringify.gsub(/\A::/, "") %}
          {% end %}
          {% enum_type = !codec && written && !sql_types[scalar] ? written.resolve? : nil %}
          {% if enum_type && enum_type < ::Enum %}
            {% if enum_type.annotation(Flags) %}
              {% problem = "Field '#{name.id}' is the @[Flags] enum #{enum_type}, " +
                           "whose value can be several members at once.\n" +
                           "Remediation: store one member per field, " +
                           "or write a codec for the flags." %}
              {% declaration.raise problem + declaration_at %}
            {% end %}
            {% unless declaration.value.is_a?(Nop) %}
              {% problem = "Enum field '#{name.id}' takes no default.\n" +
                           "Remediation: set the member in a changeset." %}
              {% declaration.raise problem + declaration_at %}
            {% end %}
            {% pins = options["words"] %}
            {% unless pins.is_a?(NilLiteral) || pins.is_a?(NamedTupleLiteral) %}
              {% problem = "words: on field '#{name.id}' takes a named tuple of members " +
                           "and the words they keep, like `words: {held: \"on_hold\"}`." %}
              {% statement.raise problem + statement_at %}
            {% end %}
            {% members = enum_type.constants.map(&.stringify) %}
            {% keys = members.map(&.underscore) %}
            {% words = [] of Nil %}
            {% for member in members %}
              {% words << member.underscore %}
            {% end %}
            {% unless pins.is_a?(NilLiteral) %}
              {% for key, word in pins %}
                {% key = key.id.stringify %}
                {% unless keys.includes?(key) %}
                  {% problem = "words: on field '#{name.id}' names #{key.id}, which is not " +
                               "a member of #{enum_type}.\n" +
                               "Remediation: name a member as its word would be, one of " +
                               "#{keys.join(", ").id}." %}
                  {% statement.raise problem + statement_at %}
                {% end %}
                {% unless word.is_a?(StringLiteral) && word =~ /\A[A-Za-z][A-Za-z0-9_]*\z/ %}
                  {% problem = "words: on field '#{name.id}' gives #{key.id} the word " +
                               "#{word}, which is not a string of letters, digits and " +
                               "underscores that starts with a letter.\n" +
                               "Remediation: write a word like \"#{key.id}\"." %}
                  {% statement.raise problem + statement_at %}
                {% end %}
                {% for candidate, index in keys %}
                  {% words[index] = word if candidate == key %}
                {% end %}
              {% end %}
            {% end %}
            {% for word, index in words %}
              {% if words.select { |other| other == word }.size > 1 %}
                {% problem = "Enum field '#{name.id}' stores the word #{word.id} for more " +
                             "than one member of #{enum_type}.\n" +
                             "Remediation: give one of them another word with " +
                             "`words: {#{keys[index].id}: \"...\"}`." %}
                {% statement.raise problem + statement_at %}
              {% end %}
            {% end %}
            {% enum_codecs << {name: name, type: enum_type, members: members, words: words} %}
            {% codec = parse_type("::#{@type}::SugarWords#{name.camelcase.id}") %}
            {% digest = 5381 %}
            {% for character in words.join(",").chars %}
              {% digest = (digest * 33 + character.ord) % 1000003 %}
            {% end %}
            {% quoted = words.map { |word| "'#{word.id}'" }.join(", ") %}
            {% check_declarations << {
                 node:       statement,
                 suffix:     "#{name.id}_#{digest}",
                 column:     nil,
                 range:      nil,
                 expression: "\"#{name.id}\" IN (#{quoted.id})",
               } %}
          {% elsif !options["words"].is_a?(NilLiteral) %}
            {% problem = "Field '#{name.id}' is not an enum, so it takes no words:.\n" +
                         "Remediation: remove words:, which pins the stored word " +
                         "of an enum member." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% unless (codec && scalar) || sql_types[scalar] %}
            {% problem = "Unsupported type `#{type}` for field '#{name.id}'.\n" +
                         "Supported: String, Int32, Int64, UUID, Bool, Float64, Time " +
                         "and enums, each optionally nilable (`String?`).\n" +
                         "Remediation: declare `field #{name.id} : String` " +
                         "(or another supported type), or store the type through a codec: " +
                         "`field #{name.id} : #{type}, codec: SomeCodec`." %}
            {% declaration.raise problem + declaration_at %}
          {% end %}
          {% alias_type = "::#{@type}::SugarType#{name.camelcase.id}" %}
          {% if codec && !declaration.value.is_a?(Nop) %}
            {% problem = "Field '#{name.id}' has codec: #{codec}, so it takes no default.\n" +
                         "Remediation: set the value in a changeset." %}
            {% declaration.raise problem + declaration_at %}
          {% end %}
          {% value = declaration.value %}
          {% default = nil %}
          {% literal = nil %}
          {% integer_type = %w(Int32 Int64).includes?(scalar) %}
          {% number = value.is_a?(NumberLiteral) %}
          {% whole = number && value.kind.stringify =~ /\A:[iu]/ %}
          {% if value.is_a?(Nop) %}
          {% elsif value.is_a?(NilLiteral) %}
            {% unless nullable %}
              {% problem = "Field '#{name.id} : #{type}' cannot default to nil.\n" +
                           "Remediation: make it `#{scalar.id}?` " +
                           "or give a #{scalar.id} literal default." %}
              {% declaration.raise problem + declaration_at %}
            {% end %}
          {% elsif number && (scalar == "Float64" || (integer_type && whole)) %}
            {% digits = value.stringify.gsub(/_?[iuf](8|16|32|64|128)\z/, "") %}
            {% default = digits.gsub(/_/, "") %}
            {% literal = value %}
          {% elsif value.is_a?(StringLiteral) && scalar == "String" %}
            {% default = "'" + value.gsub(/'/, "''") + "'" %}
            {% literal = value %}
          {% elsif value.is_a?(BoolLiteral) && scalar == "Bool" %}
            {% default = value.stringify %}
            {% literal = value %}
          {% else %}
            {% problem = "Default `#{value}` for field '#{name.id} : #{type}' " +
                         "is not a compile-time #{scalar.id} literal.\n" +
                         "Defaults become SQL column defaults, so they must be literals " +
                         "(`5`, `\"x\"`, `true`, `2.5`); Time fields take none.\n" +
                         "Remediation: write a literal default, " +
                         "or drop it and set the value in a changeset." %}
            {% declaration.raise problem + declaration_at %}
          {% end %}
          {% is_primary = false %}
          {% if options.keys.includes?("primary") %}
            {% unless options["primary"].is_a?(BoolLiteral) %}
              {% problem = "primary: takes `true` or `false`.\n" +
                           "Remediation: write " +
                           "`field #{name.id} : UUID, primary: true`." %}
              {% statement.raise problem + statement_at %}
            {% end %}
            {% is_primary = options["primary"] == true %}
          {% end %}
          {% if is_primary %}
            {% unless (scalar == "Int64" || scalar == "UUID") && !nullable &&
                        value.is_a?(Nop) && !codec %}
              {% problem = "The primary key '#{name.id}' must be a non-nilable UUID or Int64 " +
                           "without a default: SugarORM mints a UUID key before the insert, " +
                           "and the database assigns an Int64 key as an identity column.\n" +
                           "Remediation: declare " +
                           "`field #{name.id} : UUID, primary: true`." %}
              {% declaration.raise problem + declaration_at %}
            {% end %}
            {% unless primary.empty? %}
              {% problem = "#{@type} already has the primary key '#{primary[0].id}'.\n" +
                           "Remediation: keep a single `primary: true` field." %}
              {% declaration.raise problem + declaration_at %}
            {% end %}
            {% primary << name %}
          {% end %}
          {% if options.keys.includes?("version") %}
            {% unless options["version"].is_a?(BoolLiteral) %}
              {% problem = "version: takes `true` or `false`.\n" +
                           "Remediation: write " +
                           "`field #{name.id} : Int32, version: true`." %}
              {% statement.raise problem + statement_at %}
            {% end %}
            {% if options["version"] == true %}
              {% unless integer_type && !nullable && !codec && !is_primary && value.is_a?(Nop) %}
                {% problem = "The version field '#{name.id}' must be a non-nilable " +
                             "Int32 or Int64 without a default; it starts at 0.\n" +
                             "Remediation: declare " +
                             "`field #{name.id} : Int32, version: true`." %}
                {% declaration.raise problem + declaration_at %}
              {% end %}
              {% unless versions.empty? %}
                {% problem = "#{@type} already has the version field '#{versions[0].id}'.\n" +
                             "Remediation: keep a single `version: true` field." %}
                {% declaration.raise problem + declaration_at %}
              {% end %}
              {% default = "0" %}
              {% literal = scalar == "Int64" ? 0_i64 : 0 %}
              {% versions << name %}
            {% end %}
          {% end %}
          {% renamed = nil %}
          {% if options.keys.includes?("renamed_from") %}
            {% source = options["renamed_from"] %}
            {% symbol = source.is_a?(SymbolLiteral) || source.is_a?(StringLiteral) %}
            {% old_name = symbol ? source.id.stringify : "" %}
            {% unless old_name =~ /\A[a-z][a-z0-9_]*\z/ && old_name != name %}
              {% problem = "renamed_from: must name the old column as a symbol " +
                           "other than '#{name.id}', like `renamed_from: :email`." %}
              {% statement.raise problem + statement_at %}
            {% end %}
            {% renamed = source.id.stringify %}
          {% end %}
          {% column_type = codec ? alias_type : "::#{scalar.id}" %}
          {% resolved = codec ? (codec.is_a?(Generic) ? codec.name : codec).resolve? : nil %}
          {% orderable = false %}
          {% if resolved && resolved.has_constant?("ORDERABLE") %}
            {% orderable = resolved.constant("ORDERABLE").stringify == "true" %}
          {% end %}
          {% containable = false %}
          {% if resolved && resolved.has_constant?("CONTAINABLE") %}
            {% containable = resolved.constant("CONTAINABLE").stringify == "true" %}
          {% end %}
          {% if is_primary && scalar == "UUID" %}
            {% default = "uuidv7()" %}
          {% end %}
          {% columns << {
               node:         declaration,
               name:         name,
               declared:     nullable ? "#{scalar.id}?" : scalar,
               type:         nullable ? "#{column_type.id} | ::Nil" : column_type,
               scalar:       scalar,
               nullable:     nullable,
               sql_type:     codec ? nil : sql_types[scalar],
               default:      default,
               literal:      literal,
               primary:      is_primary,
               identity:     is_primary && scalar == "Int64",
               system:       is_primary,
               renamed_from: renamed,
               codec:        codec,
               orderable:    orderable,
               containable:  containable,
               written:      written,
               references:   nil,
             } %}

        {% elsif kind == "timestamps" %}
          {% unless statement.args.empty? && named.empty? %}
            {% problem = "timestamps takes no arguments; " +
                         "it adds created_at and updated_at." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% unless timestamps.empty? %}
            {% problem = "timestamps is declared twice.\n" +
                         "Remediation: keep one `timestamps`." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% timestamps << true %}
          {% for stamp in %w(created_at updated_at) %}
            {% columns << {
                 node:         statement,
                 name:         stamp,
                 declared:     "Time",
                 type:         "::Time",
                 scalar:       "Time",
                 nullable:     false,
                 sql_type:     "timestamp with time zone",
                 default:      "CURRENT_TIMESTAMP",
                 literal:      nil,
                 primary:      false,
                 identity:     false,
                 system:       true,
                 renamed_from: nil,
                 codec:        nil,
                 orderable:    false,
                 written:      nil,
                 references:   nil,
               } %}
          {% end %}

        {% elsif %w(belongs_to has_many has_one tenant).includes?(kind) %}
          {% if kind == "tenant" && !::SugarORM.has_constant?("Tenancy") %}
            {% problem = "tenant needs require \"caramel/tenancy\".\n" +
                         "Remediation: add it after require \"caramel\" " +
                         "in config/application.cr." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% declaration = statement.args[0] %}
          {% typed = statement.args.size == 1 && declaration.is_a?(TypeDeclaration) %}
          {% unless typed && declaration.value.is_a?(Nop) %}
            {% example = kind == "has_many" ? "users : User" : "team : Team" %}
            {% example = kind == "tenant" ? "account : Account" : example %}
            {% problem = "#{kind.id} expects `#{kind.id} name : Type`, " +
                         "like `#{kind.id} #{example.id}`." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% if kind == "tenant" && !tenants.empty? %}
            {% problem = "tenant is declared twice.\n" +
                         "Remediation: keep one tenant name : Type." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% declaration_at = "\n  --> #{declaration.filename.id}:" +
                              "#{declaration.line_number}:#{declaration.column_number}" %}
          {% name = declaration.var.stringify %}
          {% target = declaration.type %}
          {% optional = false %}
          {% if target.is_a?(Union) && kind == "belongs_to" %}
            {% others = target.types.reject do |member|
                 member.stringify.gsub(/\A::/, "") == "Nil"
               end %}
            {% if target.types.size == 2 && others.size == 1 %}
              {% optional = true %}
              {% target = others[0] %}
            {% end %}
          {% end %}
          {% unless target.is_a?(Path) %}
            {% nilable = kind == "belongs_to" ? ", optionally nilable (`User?`)" : "" %}
            {% problem = "#{kind.id} '#{name.id}' must name one schema type#{nilable.id}, " +
                         "not `#{declaration.type}`." %}
            {% declaration.raise problem + declaration_at %}
          {% end %}
          {% on_delete = "NO ACTION" %}
          {% key = nil %}
          {% for argument in named %}
            {% option = argument.value %}
            {% symbol = option.is_a?(SymbolLiteral) || option.is_a?(StringLiteral) %}
            {% if kind == "belongs_to" && argument.name.stringify == "on_delete" %}
              {% actions = {"cascade" => "CASCADE", "restrict" => "RESTRICT",
                            "set_null" => "SET NULL"} %}
              {% chosen = symbol ? actions[option.id.stringify] : nil %}
              {% unless chosen %}
                {% problem = "belongs_to #{name.id}: on_delete: takes :cascade, :restrict " +
                             "or :set_null, not `#{option}`." %}
                {% statement.raise problem + statement_at %}
              {% end %}
              {% on_delete = chosen %}
            {% else %}
              {% keyed = argument.name.stringify == "foreign_key" && kind.starts_with?("has_") %}
              {% unless keyed && symbol && option.id.stringify =~ /\A[a-z][a-z0-9_]*\z/ %}
                {% remedy = "the only option is `foreign_key: :column`" %}
                {% if kind == "belongs_to" %}
                  {% remedy = "belongs_to takes only on_delete: :cascade, :restrict or " +
                              ":set_null; its column is `#{name.id}_id`" %}
                {% elsif kind == "tenant" %}
                  {% remedy = "tenant takes no options; its column is `#{name.id}_id`" %}
                {% end %}
                {% problem = "Unknown #{kind.id} option '#{argument.name}'.\n" +
                             "Remediation: #{remedy.id}." %}
                {% statement.raise problem + statement_at %}
              {% end %}
              {% key = argument.value.id.stringify %}
            {% end %}
          {% end %}
          {% if kind == "belongs_to" || kind == "tenant" %}
            {% key = name + "_id" %}
            {% if on_delete == "SET NULL" && !optional %}
              {% problem = "belongs_to #{name.id}: on_delete: :set_null needs a nilable " +
                           "reference, like `belongs_to #{name.id} : #{target}?`: " +
                           "its column #{key.id} is NOT NULL." %}
              {% statement.raise problem + statement_at %}
            {% end %}
            {% tenant_key = kind == "tenant" %}
            {% alias_name = "#{@type}::SugarKey#{key.camelcase.id}" %}
            {% columns << {
                 node:         declaration,
                 name:         key,
                 declared:     optional ? "::#{alias_name.id}?" : "::#{alias_name.id}",
                 type:         optional ? "::#{alias_name.id} | ::Nil" : "::#{alias_name.id}",
                 scalar:       alias_name,
                 nullable:     optional,
                 sql_type:     nil,
                 default:      nil,
                 literal:      nil,
                 primary:      false,
                 identity:     false,
                 system:       tenant_key,
                 renamed_from: nil,
                 codec:        nil,
                 orderable:    false,
                 written:      nil,
                 references:   target,
               } %}
            {% foreign_keys << {
                 name:      "fk_#{table.id}_#{key.id}",
                 column:    key,
                 target:    target,
                 tenant:    tenant_key,
                 on_delete: on_delete,
                 node:      declaration,
               } %}
            {% if tenant_key %}
              {% tenants << {node: declaration, name: name, column: key, target: target} %}
            {% else %}
              {% indexes << {
                   name:    "index_#{table.id}_on_#{key.id}",
                   columns: [key],
                   unique:  false,
                   tenant:  false,
                   where:   nil,
                   suffix:  "",
                 } %}
            {% end %}
          {% else %}
            {% key = key || owner_key %}
          {% end %}
          {% associations << {
               node:     declaration,
               name:     name,
               kind:     kind == "tenant" ? "belongs_to" : kind,
               target:   target,
               key:      key,
               optional: optional,
             } %}

        {% elsif kind == "index" %}
          {% symbols = statement.args.all? do |argument|
               argument.is_a?(SymbolLiteral) || argument.is_a?(StringLiteral)
             end %}
          {% unless !statement.args.empty? && symbols %}
            {% problem = "index expects column symbols, " +
                         "like `index :name, unique: true`." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% unique = false %}
          {% predicate = nil %}
          {% gin = false %}
          {% for argument in named %}
            {% option = argument.name.stringify %}
            {% if option == "unique" && argument.value.is_a?(BoolLiteral) %}
              {% unique = argument.value %}
            {% elsif option == "gin" && argument.value.is_a?(BoolLiteral) %}
              {% gin = argument.value %}
            {% elsif option == "where" && argument.value.is_a?(StringLiteral) %}
              {% predicate = argument.value %}
              {% if predicate.strip.empty? || predicate =~ /;/ %}
                {% problem = "index where: takes one SQL condition without ';', " +
                             "like `where: \"deleted_at IS NULL\"`." %}
                {% statement.raise problem + statement_at %}
              {% end %}
            {% else %}
              {% problem = "Unknown index option '#{argument.name}'.\n" +
                           "Remediation: an index takes `unique: true`, " +
                           "`where: \"SQL condition\"` and `gin: true`." %}
              {% statement.raise problem + statement_at %}
            {% end %}
          {% end %}
          {% explicit_indexes << {
               node:    statement,
               columns: statement.args.map(&.id.stringify),
               unique:  unique,
               where:   predicate,
               gin:     gin,
             } %}

        {% elsif kind == "json" %}
          {% symbols = statement.args.all? do |argument|
               argument.is_a?(SymbolLiteral) || argument.is_a?(StringLiteral)
             end %}
          {% unless !statement.args.empty? && symbols && named.empty? %}
            {% problem = "json expects column symbols, like `json :id, :title`." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% if json_line %}
            {% problem = "#{@type} declares json twice.\n" +
                         "Remediation: list every column a client may read in one `json` line." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% json_line = {node: statement, columns: statement.args.map(&.id.stringify)} %}

        {% elsif kind == "drop_column" %}
          {% dropped = statement.args[0] %}
          {% single = statement.args.size == 1 && named.empty? %}
          {% symbol = dropped.is_a?(SymbolLiteral) || dropped.is_a?(StringLiteral) %}
          {% unless single && symbol && dropped.id.stringify =~ /\A[a-z][a-z0-9_]*\z/ %}
            {% problem = "drop_column expects one column symbol, " +
                         "like `drop_column :legacy_code`." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% drops << {node: statement, name: statement.args[0].id.stringify} %}

        {% elsif kind == "check" %}
          {% suffixed = statement.args.size == 2 && named.empty? %}
          {% suffixed = suffixed && (statement.args[0].is_a?(SymbolLiteral) ||
                                     statement.args[0].is_a?(StringLiteral)) %}
          {% suffixed = suffixed && statement.args[1].is_a?(StringLiteral) %}
          {% suffixed = suffixed && statement.args[0].id.stringify =~ /\A[a-z][a-z0-9_]*\z/ %}
          {% if statement.args.empty? && !named.empty? %}
            {% for argument in named %}
              {% check_declarations << {
                   node:       statement,
                   suffix:     argument.name.stringify,
                   column:     argument.name.stringify,
                   range:      argument.value,
                   expression: nil,
                 } %}
            {% end %}
          {% elsif suffixed %}
            {% check_declarations << {
                 node:       statement,
                 suffix:     statement.args[0].id.stringify,
                 column:     nil,
                 range:      nil,
                 expression: statement.args[1],
               } %}
          {% else %}
            {% problem = "check expects column ranges or one named SQL expression, " +
                         "like `check stock: 0..`, `check quantity: 1..10` " +
                         "or `check :dates, \"starts_at < ends_at\"`." %}
            {% statement.raise problem + statement_at %}
          {% end %}
        {% elsif kind == "band" %}
          {% field = statement.args.empty? ? nil : statement.args[0] %}
          {% field_ok = statement.args.size == 1 && (
               field.is_a?(SymbolLiteral) || field.is_a?(StringLiteral) ||
               (field.is_a?(Call) && field.receiver.is_a?(Nop) && field.args.empty?)
             ) %}
          {% unless field_ok && !named.empty? %}
            {% problem = "band expects a field and named ranges, " +
                         "like `band copies, scarce: 1..3, plenty: 4..`." %}
            {% statement.raise problem + statement_at %}
          {% end %}
          {% for argument in named %}
            {% band_declarations << {
                 node:   statement,
                 column: field.id.stringify,
                 name:   argument.name.stringify,
                 range:  argument.value,
               } %}
          {% end %}

        {% else %}
          {% problem = "Unknown schema declaration '#{kind.id}'.\n" + holds_only %}
          {% statement.raise problem + statement_at %}
        {% end %}
      {% end %}

      {% if primary.empty? %}
        {% problem = "#{@type} has no primary key.\n" +
                     "Remediation: add `field id : UUID, primary: true` " +
                     "to the schema block of #{@type}." %}
        {% table.raise problem + table_at %}
      {% end %}
      {% tenant = tenants.empty? ? nil : tenants[0] %}
      {% if tenant %}
        {% tenant_column = tenant[:column] %}
        {% tenant_index = {
             name:    "index_#{table.id}_on_#{tenant_column.id}_and_#{primary[0].id}",
             columns: [tenant_column, primary[0]],
             unique:  true,
             tenant:  true,
             where:   nil,
             suffix:  "",
           } %}
        {% indexes = [tenant_index] + indexes %}
      {% end %}
      {% names = [] of Nil %}
      {% for column in columns %}
        {% node = column[:node] %}
        {% node_at = "\n  --> #{node.filename.id}:" +
                     "#{node.line_number}:#{node.column_number}" %}
        {% unless column[:name] =~ /\A[a-z][a-z0-9_]*\z/ %}
          {% problem = "Column name '#{column[:name].id}' must be lowercase snake_case." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% if names.includes?(column[:name]) %}
          {% problem = "#{@type} declares the column '#{column[:name].id}' twice.\n" +
                       "Remediation: remove the duplicate " +
                       "(timestamps adds created_at/updated_at; " +
                       "belongs_to x and tenant x add x_id)." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% if reserved.includes?(column[:name]) %}
          {% problem = "'#{column[:name].id}' is reserved by SugarORM or Crystal " +
                       "and cannot be a field name.\n" +
                       "Remediation: rename the field " +
                       "(use `renamed_from:` to keep existing data)." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% names << column[:name] %}
      {% end %}
      {% for association in associations %}
        {% name = association[:name] %}
        {% node = association[:node] %}
        {% if names.includes?(name) || reserved.includes?(name) %}
          {% problem = "Association '#{name.id}' " +
                       "collides with a column or reserved name.\n" +
                       "Remediation: rename the association." %}
          {% node_at = "\n  --> #{node.filename.id}:" +
                       "#{node.line_number}:#{node.column_number}" %}
          {% node.raise problem + node_at %}
        {% end %}
        {% names << name %}
      {% end %}
      {% unique_targets = [] of Nil %}
      {% for index in explicit_indexes %}
        {% node = index[:node] %}
        {% for column in index[:columns] %}
          {% unless columns.any? { |candidate| candidate[:name] == column } %}
            {% problem = "index references '#{column.id}', " +
                         "which is not a column of #{@type}.\n" +
                         "Columns: #{columns.map(&.[:name]).join(", ").id}" %}
            {% node_at = "\n  --> #{node.filename.id}:" +
                         "#{node.line_number}:#{node.column_number}" %}
            {% node.raise problem + node_at %}
          {% end %}
        {% end %}
        {% if index[:gin] %}
          {% indexed_column = columns.find { |candidate| candidate[:name] == index[:columns][0] } %}
          {% unless index[:columns].size == 1 && indexed_column[:containable] && !index[:unique] %}
            {% problem = "index gin: true takes one column whose codec is CONTAINABLE, " +
                         "such as SugarORM::JSONB(T), and is not unique.\n" +
                         "Remediation: write `index :payload, gin: true` for a jsonb field, " +
                         "or drop gin:." %}
            {% node.raise problem + "\n  --> #{node.filename.id}:" +
                          "#{node.line_number}:#{node.column_number}" %}
          {% end %}
        {% end %}
        {% index_name = "index_#{table.id}_on_#{index[:columns].join("_and_").id}" %}
        {% suffix = "" %}
        {% if index[:where] %}
          {% digest = 5381 %}
          {% for character in index[:where].chars %}
            {% digest = (digest * 33 + character.ord) % 1000003 %}
          {% end %}
          {% suffix = "_where_#{digest}" %}
          # `index_<table>_on_`, a cut list's `_<fnv8>` and `_where_` with up to seven digits
          # must fit 63 bytes, so the name keeps the start and end that mark it SugarORM's.
          {% if table.size > 30 %}
            {% problem = "A partial index needs a table name of at most 30 bytes, " +
                         "so its name fits PostgreSQL's 63 with `index_<table>_on_` and " +
                         "`_where_<digest>`; '#{table.id}' has #{table.size}.\n" +
                         "Remediation: shorten the table name, or drop where: from this index." %}
            {% node.raise problem + "\n  --> #{node.filename.id}:" +
                          "#{node.line_number}:#{node.column_number}" %}
          {% end %}
        {% end %}
        {% replaced = indexes.reject do |existing|
             existing[:name] == index_name && existing[:suffix] == suffix
           end %}
        {% indexed = index[:columns] %}
        {% if tenant && index[:unique] && !indexed.includes?(tenant[:column]) %}
          {% indexed = indexed + [tenant[:column]] %}
        {% end %}
        {% entry = {name: index_name, columns: indexed, unique: index[:unique], tenant: false,
                    where: index[:where], suffix: suffix, gin: index[:gin]} %}
        {% indexes = replaced + [entry] %}
        {% if index[:unique] && !index[:where] %}
          {% unique_targets << {key: index[:columns].join("_and_"), columns: indexed} %}
        {% end %}
      {% end %}
      # An index or key name over PostgreSQL's 63 bytes is cut and ends in `_<fnv8>`, the
      # FNV-1a 32-bit hash of the whole name, as `Catalog.index_name` and
      # `Catalog.foreign_key_name` build it at run time. A partial index's `_where_<digest>`
      # follows the cut, as in `Catalog.partial_index_name`.
      {% for entry in indexes + foreign_keys %}
        {% name = entry[:name] %}
        {% suffix = entry[:suffix] || "" %}
        {% limit = 63 - suffix.size %}
        {% if name.size > limit %}
          {% hash = 2166136261 %}
          {% for char in name.chars %}
            {% hash = ((hash ^ char.ord) * 16777619) % 4294967296 %}
          {% end %}
          {% digits = "0123456789abcdef".chars %}
          {% hex = [28, 24, 20, 16, 12, 8, 4, 0].map { |shift| digits[(hash >> shift) & 15] } %}
          {% name = "#{name[0...(limit - 9)].id}_#{hex.join("").id}" %}
        {% end %}
        {% entry[:name] = name + suffix %}
      {% end %}
      {% if json_line %}
        {% node = json_line[:node] %}
        {% node_at = "\n  --> #{node.filename.id}:" +
                     "#{node.line_number}:#{node.column_number}" %}
        {% listed = [] of Nil %}
        {% for column in json_line[:columns] %}
          {% unless columns.any? { |candidate| candidate[:name] == column } %}
            {% problem = "json lists '#{column.id}', " +
                         "which is not a column of #{@type}.\n" +
                         "Columns: #{columns.map(&.[:name]).join(", ").id}" %}
            {% node.raise problem + node_at %}
          {% end %}
          {% if listed.includes?(column) %}
            {% node.raise "json lists '#{column.id}' twice." + node_at %}
          {% end %}
          {% listed << column %}
        {% end %}
      {% end %}
      {% checks = [] of Nil %}
      {% for check in check_declarations %}
        {% node = check[:node] %}
        {% node_at = "\n  --> #{node.filename.id}:" +
                     "#{node.line_number}:#{node.column_number}" %}
        {% constraint = "check_#{table.id}_#{check[:suffix].id}" %}
        {% entry = {name: constraint, column: nil, min: nil, max: nil, expression: nil} %}
        {% if check[:expression] %}
          {% if check[:expression] =~ /;/ %}
            {% problem = "check :#{check[:suffix].id}: takes one SQL expression without ';'." %}
            {% node.raise problem + node_at %}
          {% end %}
          {% entry = {
               name:       constraint,
               column:     nil,
               min:        nil,
               max:        nil,
               expression: check[:expression],
             } %}
        {% else %}
          {% column = check[:column] %}
          {% found = columns.find { |candidate| candidate[:name] == column } %}
          {% unless found %}
            {% problem = "check references '#{column.id}', " +
                         "which is not a column of #{@type}.\n" +
                         "Columns: #{columns.map(&.[:name]).join(", ").id}" %}
            {% node.raise problem + node_at %}
          {% end %}
          {% integer = found[:scalar] == "Int32" || found[:scalar] == "Int64" %}
          {% unless integer && !found[:codec] %}
            {% problem = "check #{column.id}: needs an Int32 or Int64 field, " +
                         "but '#{column.id}' is #{found[:declared].id}.\n" +
                         "Remediation: use a named SQL expression, " +
                         "like `check :#{column.id}_rule, \"…\"`." %}
            {% node.raise problem + node_at %}
          {% end %}
          {% range = check[:range] %}
          {% bounded = false %}
          {% if range.is_a?(RangeLiteral) && !range.excludes_end? %}
            {% ends = [range.begin, range.end] %}
            {% literals = ends.reject(&.is_a?(Nop)) %}
            {% whole = literals.all? { |bound| bound.is_a?(NumberLiteral) } %}
            {% whole = whole && literals.all? { |bound| bound.kind.stringify =~ /\A:[iu]/ } %}
            {% bounded = whole && !literals.empty? %}
          {% end %}
          {% unless bounded %}
            {% problem = "check #{column.id}: takes an inclusive range of integer " +
                         "literals, like `0..`, `..10` or `1..10`." %}
            {% node.raise problem + node_at %}
          {% end %}
          {% lo, hi = nil, nil %}
          {% unless range.begin.is_a?(Nop) %}
            {% lo = range.begin.stringify.gsub(/_?[iu](8|16|32|64|128)\z/, "").gsub(/_/, "") %}
          {% end %}
          {% unless range.end.is_a?(Nop) %}
            {% hi = range.end.stringify.gsub(/_?[iu](8|16|32|64|128)\z/, "").gsub(/_/, "") %}
          {% end %}
          {% if lo && hi && range.begin > range.end %}
            {% problem = "check #{column.id}: #{lo.id}..#{hi.id} is empty.\n" +
                         "Remediation: put the lower bound first." %}
            {% node.raise problem + node_at %}
          {% end %}
          {% entry = {name: constraint, column: column, min: lo, max: hi, expression: nil} %}
        {% end %}
        {% if checks.any? { |existing| existing[:name] == constraint } %}
          {% problem = "#{@type} declares the check #{constraint.id} twice.\n" +
                       "Remediation: give each check its own name; " +
                       "a range check is named after its column." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% if constraint.size > 63 %}
          {% problem = "The check name #{constraint.id} is longer than " +
                       "PostgreSQL's 63-byte limit.\n" +
                       "Remediation: shorten the check's name or the table name." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% checks << entry %}
      {% end %}
      {% bands = [] of Nil %}
      {% for band in band_declarations %}
        {% node = band[:node] %}
        {% node_at = "\n  --> #{node.filename.id}:" +
                     "#{node.line_number}:#{node.column_number}" %}
        {% column = band[:column] %}
        {% found = columns.find { |candidate| candidate[:name] == column } %}
        {% unless found %}
          {% problem = "band references '#{column.id}', " +
                       "which is not a column of #{@type}.\n" +
                       "Columns: #{columns.map(&.[:name]).join(", ").id}" %}
          {% node.raise problem + node_at %}
        {% end %}
        {% floating = found[:scalar] == "Float64" %}
        {% numeric = floating || found[:scalar] == "Int32" || found[:scalar] == "Int64" %}
        {% unless numeric && !found[:codec] %}
          {% problem = "band #{column.id}: needs an Int32, Int64 or Float64 field, " +
                       "but '#{column.id}' is #{found[:declared].id}.\n" +
                       "Remediation: name bands only on a numeric column." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% range = band[:range] %}
        {% unless range.is_a?(RangeLiteral) %}
          {% problem = "band #{column.id}: #{band[:name].id} takes a range literal, " +
                       "like `#{band[:name].id}: 1..3`." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% literals = [range.begin, range.end].reject(&.is_a?(Nop)) %}
        {% pattern = floating ? /\A:f/ : /\A:[iu]/ %}
        {% typed = !literals.empty? && literals.all? { |bound| bound.is_a?(NumberLiteral) } %}
        {% typed = typed && literals.all? { |bound| bound.kind.stringify =~ pattern } %}
        {% unless typed %}
          {% problem = "band #{column.id}: #{band[:name].id} takes a range of " +
                       "#{floating ? "Float64".id : found[:scalar].id} literals, " +
                       "but '#{column.id}' is #{found[:declared].id}." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% low = range.begin.is_a?(Nop) ? nil : range.begin %}
        {% high = range.end.is_a?(Nop) ? nil : range.end %}
        {% if low && high && (low > high || (low == high && range.excludes_end?)) %}
          {% problem = "band #{column.id}: #{band[:name].id} is an empty range.\n" +
                       "Remediation: put the lower bound first." %}
          {% node.raise problem + node_at %}
        {% end %}
        {% suffix = floating ? "f64" : (found[:scalar] == "Int64" ? "i64" : "i32") %}
        {% strip = /_|[iuf](8|16|32|64|128)\z/ %}
        {% low_text = low ? "#{low.stringify.gsub(strip, "").id}_#{suffix.id}" : "" %}
        {% high_text = high ? "#{high.stringify.gsub(strip, "").id}_#{suffix.id}" : "" %}
        {% entry = {
             column:    column,
             name:      band[:name],
             low:       low,
             high:      high,
             low_text:  low_text,
             high_text: high_text,
             exclusive: range.excludes_end?,
             suffix:    suffix,
             nullable:  found[:nullable],
           } %}
        {% for earlier in bands %}
          {% if earlier[:column] == column %}
            {% if earlier[:name] == band[:name] %}
              {% problem = "band #{column.id}: the name #{band[:name].id} is used twice.\n" +
                           "Remediation: give each band its own name." %}
              {% node.raise problem + node_at %}
            {% end %}
            {% other_low = earlier[:low] %}
            {% other_high = earlier[:high] %}
            {% before = high.is_a?(NilLiteral) || other_low.is_a?(NilLiteral) ||
                        (entry[:exclusive] ? other_low < high : other_low <= high) %}
            {% after = other_high.is_a?(NilLiteral) || low.is_a?(NilLiteral) ||
                       (earlier[:exclusive] ? low < other_high : low <= other_high) %}
            {% if before && after %}
              {% problem = "band #{column.id}: #{earlier[:name].id} and #{band[:name].id} " +
                           "overlap.\n" +
                           "Remediation: make each value belong to one band at most." %}
              {% node.raise problem + node_at %}
            {% end %}
          {% end %}
        {% end %}
        {% bands << entry %}
      {% end %}
      {% for drop in drops %}
        {% if columns.any? { |column| column[:name] == drop[:name] } %}
          {% problem = "drop_column :#{drop[:name].id} " +
                       "names a declared column of #{@type}.\n" +
                       "Remediation: remove the field declaration, " +
                       "or remove the drop_column." %}
          {% node = drop[:node] %}
          {% node_at = "\n  --> #{node.filename.id}:" +
                       "#{node.line_number}:#{node.column_number}" %}
          {% node.raise problem + node_at %}
        {% end %}
      {% end %}
      {% primary_key = primary[0] %}
      {% key_column = columns.find { |column| column[:primary] } %}

      SUGAR_TABLE = {{ table }}

      # The type of this schema's primary key: a UUID SugarORM mints, or an Int64 the
      # database assigns.
      alias PrimaryKey = ::{{ key_column[:scalar].id }}

      # The primary key's type by name, "UUID" or "Int64", for macros. Libraries outside
      # the framework read it at compile time, so changing its name, its value's form or
      # its meaning breaks them.
      SUGAR_KEY = {{ key_column[:scalar] }}

      # :nodoc:
      # The primary key's SQL type, which a foreign key to this schema takes.
      def self.__sugar_primary_sql_type : String
        {{ key_column[:sql_type] }}
      end

      # Column metadata read at compile time by changeset params.
      SUGAR_FIELDS = {
        {% for column in columns %}
          {{ column[:name].id }}: {
            type:       {{ column[:type] }},
            declared:   {{ column[:declared] }},
            nullable:   {{ column[:nullable] }},
            system:     {{ column[:system] }},
            primary:    {{ column[:primary] }},
            references: {{ column[:references] ? true : false }},
          },
        {% end %}
      }

      # The unique indexes a changeset `upsert` may target, by declared columns.
      {% if unique_targets.empty? %}
        SUGAR_UNIQUE_INDEXES = {} of String => Array(String)
      {% else %}
        SUGAR_UNIQUE_INDEXES = {
          {% for target in unique_targets %}
            {{ target[:key] }} => {{ target[:columns] }},
          {% end %}
        } of String => Array(String)
      {% end %}

      {% unless versions.empty? %}
        # The column that counts a record's updates.
        SUGAR_VERSION = {{ versions[0] }}
      {% end %}

      # The version column's name, or nil when the schema has none.
      def self.__sugar_version_column : String?
        {% if versions.empty? %}
          nil
        {% else %}
          {{ versions[0] }}
        {% end %}
      end

      {% if tenant %}
        # The column that names each row's tenant; a schema with no tenant has no such
        # constant. Libraries outside the framework test for it at compile time, so
        # changing its name, its presence or its meaning breaks them.
        SUGAR_TENANT = {{ tenant[:column] }}

        def self.__sugar_tenant_column : String
          {{ tenant[:column] }}
        end

        # The tenant id statements are scoped to; nil inside
        # Caramel::Tenancy.without.
        def self.__sugar_tenant_scope : {{ tenant[:target] }}::PrimaryKey?
          ::SugarORM::Tenancy.scope({{ @type.stringify }})
        end

        # The tenant id a new row belongs to.
        def self.__sugar_tenant_stamp : {{ tenant[:target] }}::PrimaryKey
          ::SugarORM::Tenancy.stamp({{ @type.stringify }})
        end
      {% end %}

      enum Field
        {% for column in columns %}
          {{ column[:name].camelcase.id }}
        {% end %}
      end

      # The fields `page(by:)` orders by: never nil, not the key, and ordered as their values
      # are. A codec field qualifies when its codec is ORDERABLE.
      {% pageable = columns.select do |column|
           kept = !column[:nullable] && !column[:primary]
           ordered = column[:codec] ? column[:orderable] : (
             %w(Int32 Int64 UUID Float64 Time String).includes?(column[:scalar]) ||
             column[:references]
           )
           kept && ordered
         end %}
      {% for column in pageable %}
        # The one value `page(by: :{{ column[:name].id }})` takes, so each field's page has its
        # own cursor type.
        enum PageBy{{ column[:name].camelcase.id }}
          {{ column[:name].camelcase.id }}
        end
      {% end %}

      {% nullable = columns.select { |column| column[:nullable] } %}

      {% for column in nullable %}
        # Returned by `where({{ column[:name].id }}: value)` when *value* may be
        # nil. It defines no query methods, so using it fails to compile at the
        # caller's line, with the remediation in the type's name.
        struct {{ column[:name].camelcase.id }}MayBeNil(Remediation) < ::SugarORM::MayBeNil
        end
      {% end %}

      # The containable columns whose codec is `SugarORM::JSONB(T)`, so `containing` can be
      # checked against `T`.
      {% documented = columns.select do |column|
           codec = column[:codec]
           column[:containable] && codec.is_a?(Generic) &&
             codec.name.resolve == ::SugarORM::JSONB
         end %}
      {% for column in documented %}
        # Returned by `where({{ column[:name].id }}: containing(document))` when the document
        # names a key or a value type the field's type does not have. It defines no query
        # methods, so using it fails to compile at the caller's line, with the remediation in
        # the type's name.
        struct {{ column[:name].camelcase.id }}DocumentMismatch(Remediation) <
          ::SugarORM::DocumentMismatch
        end
      {% end %}

      {% for column_name in bands.map(&.[:column]).uniq %}
        {% mine = bands.select { |band| band[:column] == column_name } %}
        {% camel = column_name.camelcase %}
        {% suffix = mine[0][:suffix] %}
        {% scalar_name = suffix == "f64" ? "Float64" : (suffix == "i64" ? "Int64" : "Int32") %}
        {% nilable_band = mine[0][:nullable] %}
        # The named ranges of `{{ column_name.id }}`.
        enum {{ camel.id }}Band
          {% for band in mine %}
            {{ band[:name].camelcase.id }}
          {% end %}
        end

        # The first band that holds *value*, or nil.
        def self.{{ column_name.id }}_band(
          value : ::{{ scalar_name.id }}{% if nilable_band %} | ::Nil{% end %}
        ) : {{ camel.id }}Band?
          {% if nilable_band %}
            return nil if value.nil?
          {% end %}
          {% for band in mine %}
            {% tests = [] of Nil %}
            {% unless band[:low_text] == "" %}
              {% tests << "value >= #{band[:low_text].id}" %}
            {% end %}
            {% unless band[:high_text] == "" %}
              {% tests << "value #{band[:exclusive] ? "<".id : "<=".id} #{band[:high_text].id}" %}
            {% end %}
            return {{ camel.id }}Band::{{ band[:name].camelcase.id }} if {{ tests.join(" && ").id }}
          {% end %}
          nil
        end

        # :nodoc:
        # The range a band names, for keyword `where`.
        def self.__sugar_band_{{ column_name.id }}(band : {{ camel.id }}Band)
          case band
          {% for band in mine %}
            {% dots = band[:exclusive] ? "..." : ".." %}
            {% span = "#{band[:low_text].id}#{dots.id}#{band[:high_text].id}" %}
            in .{{ band[:name].id }}? then ({{ span.id }})
          {% end %}
          end
        end
      {% end %}

      {% for found in enum_codecs %}
        # Stores a member of {{ found[:type] }} as its word in the text column
        # {{ found[:name].id }}: the member's name in snake_case, unless `words:` pinned it.
        module SugarWords{{ found[:name].camelcase.id }}
          def self.sql_type : String
            "text"
          end

          def self.encode(value : ::{{ found[:type] }}) : String
            case value
            {% for member, index in found[:members] %}
              in ::{{ found[:type] }}::{{ member.id }} then {{ found[:words][index] }}
            {% end %}
            end
          end

          def self.decode(text : String) : ::{{ found[:type] }}
            case text
            {% for member, index in found[:members] %}
              when {{ found[:words][index] }} then ::{{ found[:type] }}::{{ member.id }}
            {% end %}
            else
              raise ArgumentError.new(
                "#{text.inspect} is not a word of {{ found[:type] }} " +
                "in {{ found[:name].id }}"
              )
            end
          end
        end
      {% end %}

      {% for column in columns %}
        {% if column[:codec] %}
          alias SugarType{{ column[:name].camelcase.id }} = {{ column[:written] }}
        {% end %}
        {% if column[:references] %}
          alias SugarKey{{ column[:name].camelcase.id }} = {{ column[:references] }}::PrimaryKey
        {% end %}
        getter {{ column[:name].id }} : {{ column[:type].id }}
      {% end %}

      {% parameters = columns.map do |column|
           literal = column[:literal]
           fallback = column[:nullable] ? " = nil" : ""
           fallback = literal.is_a?(NilLiteral) ? fallback : " = #{literal.stringify.id}"
           "@#{column[:name].id} : #{column[:type].id}#{fallback.id}"
         end %}
      def initialize(*, {{ parameters.join(", ").id }})
      end

      {% replacements = columns.map do |column|
           "#{column[:name].id} : #{column[:type].id} = @#{column[:name].id}"
         end %}
      {% forwarded = columns.map { |column| "#{column[:name].id}: #{column[:name].id}" } %}
      # A copy with the given fields replaced; never persists.
      def with(*, {{ replacements.join(", ").id }}) : self
        self.class.new({{ forwarded.join(", ").id }})
      end

      {% readers = columns.map do |column|
           key = column[:name].id
           if column[:codec] && column[:nullable]
             "#{key}: rows.read(::String | ::Nil).try { |text| #{column[:codec]}.decode(text) }"
           elsif column[:codec]
             "#{key}: #{column[:codec]}.decode(rows.read(::String))"
           else
             "#{key}: rows.read(#{column[:type].id})"
           end
         end %}
      # Reads one row selected with `__sugar_select_list`, in declaration order.
      def self.from_row(rows : ::DB::ResultSet) : self
        new({{ readers.join(", ").id }})
      end

      {% if json_line %}
        # Only the columns its `json` line lists, in that order; associations never.
        def to_json(json : ::JSON::Builder) : Nil
          json.object do
            {% for column in json_line[:columns] %}
              json.field {{ column }}, @{{ column.id }}
            {% end %}
          end
        end
      {% end %}

      def self.__sugar_table_name : String
        {{ table }}
      end

      def self.__sugar_quoted_table : String
        {{ "\"#{table.id}\"" }}
      end

      def self.__sugar_primary_key : String
        {{ primary_key }}
      end

      {% selected = columns.map do |column|
           column[:codec] ? "\"#{column[:name].id}\"::text" : "\"#{column[:name].id}\""
         end %}
      def self.__sugar_select_list : String
        {{ selected.join(", ") }}
      end

      def self.__sugar_column_names : Array(String)
        {{ columns.map(&.[:name]) }} of String
      end

      def self.__sugar_timestamps? : Bool
        {{ !timestamps.empty? }}
      end

      {% not_null = columns.reject { |column| column[:nullable] || column[:system] } %}
      def self.__sugar_not_null_columns : Array(String)
        {{ not_null.map(&.[:name]) }} of String
      end

      # NOT NULL columns without a default: an insert must supply them.
      def self.__sugar_required_columns : Array(String)
        {{ not_null.reject(&.[:default]).map(&.[:name]) }} of String
      end

      def self.__sugar_column(field : Field) : String
        case field
        {% for column in columns %}
        in Field::{{ column[:name].camelcase.id }} then {{ column[:name] }}
        {% end %}
        end
      end

      def __sugar_get(column : String) : ::SugarORM::Value
        case column
        {% for column in columns %}
        {% if column[:codec] %}
        when {{ column[:name] }}
          self.class.__sugar_encode_{{ column[:name].id }}(@{{ column[:name].id }})
        {% else %}
        when {{ column[:name] }} then @{{ column[:name].id }}
        {% end %}
        {% end %}
        else raise ArgumentError.new("#{self.class} has no column '#{column}'")
        end
      end

      {% for column in columns %}
        {% if column[:codec] %}
          {% sugar = "::#{@type}::SugarType#{column[:name].camelcase.id}" %}
          # Encodes a value of this codec column as the text its column stores, and nil
          # as nil; a column with no codec passes its value through. Every column has
          # one. Libraries outside the framework call it, so changing its name, arguments
          # or meaning breaks them.
          def self.__sugar_encode_{{ column[:name].id }}(
            value : {{ sugar.id }} | ::Nil
          ) : ::String?
            value.nil? ? nil : {{ column[:codec] }}.encode(value)
          end

          {% if column[:containable] %}
            # Passes the document of `containing(document)` through; it is JSON already.
            # Libraries outside the framework call it, so changing its name, arguments or
            # meaning breaks them.
            def self.__sugar_encode_{{ column[:name].id }}(
              value : ::SugarORM::Containment
            ) : ::SugarORM::Containment
              value
            end
          {% end %}

          {% if column[:orderable] %}
            # Encodes both ends of a range of this orderable codec column. Libraries
            # outside the framework call it, so changing its name, arguments or meaning
            # breaks them.
            def self.__sugar_encode_{{ column[:name].id }}(
              value : ::Range({{ sugar.id }}, {{ sugar.id }})
            ) : ::Range(::String, ::String)
              ::Range.new(
                {{ column[:codec] }}.encode(value.begin),
                {{ column[:codec] }}.encode(value.end),
                value.excludes_end?,
              )
            end

            # Encodes the start of a range with no end of this orderable codec column.
            # Libraries outside the framework call it, so changing its name, arguments
            # or meaning breaks them.
            def self.__sugar_encode_{{ column[:name].id }}(
              value : ::Range({{ sugar.id }}, ::Nil)
            ) : ::Range(::String, ::Nil)
              ::Range.new({{ column[:codec] }}.encode(value.begin), nil, value.excludes_end?)
            end

            # Encodes the end of a range with no start of this orderable codec column.
            # Libraries outside the framework call it, so changing its name, arguments
            # or meaning breaks them.
            def self.__sugar_encode_{{ column[:name].id }}(
              value : ::Range(::Nil, {{ sugar.id }})
            ) : ::Range(::Nil, ::String)
              ::Range.new(nil, {{ column[:codec] }}.encode(value.end), value.excludes_end?)
            end
          {% end %}
        {% else %}
          # Passes a value of this column through, as it has no codec; a codec column
          # encodes its value here. Every column has one. Libraries outside the
          # framework call it, so changing its name, arguments or meaning breaks them.
          def self.__sugar_encode_{{ column[:name].id }}(value)
            value
          end
        {% end %}
      {% end %}

      # :nodoc:
      # Encodes a candidate value for a column the way a changeset stores it:
      # codec columns encode a value of their type, and anything else passes.
      def self.__sugar_encode_candidate(column : String, value)
        case column
        {% for column in columns %}
        {% if column[:codec] %}
        when {{ column[:name] }}
          if value.is_a?(::{{ @type }}::SugarType{{ column[:name].camelcase.id }})
            {{ column[:codec] }}.encode(value)
          else
            value
          end
        {% end %}
        {% end %}
        else value
        end
      end

      # This record's primary key, whatever its field is named. Libraries outside the
      # framework call it, so changing its name, arguments or meaning breaks them.
      def __sugar_primary_value : PrimaryKey
        @{{ primary_key.id }}
      end

      # The SQL type of *column*, as `__sugar_table` declares it.
      def self.__sugar_sql_type(column : String) : String
        case column
        {% for column in columns %}
          {% if column[:codec] %}
            when {{ column[:name] }}
              ::SugarORM::Codec.checked_sql_type({{ column[:codec] }}.sql_type)
          {% elsif column[:references] %}
            when {{ column[:name] }}
              {{ column[:references] }}.__sugar_primary_sql_type
          {% else %}
            when {{ column[:name] }}
              {{ column[:sql_type] }}
          {% end %}
        {% end %}
        else
          raise ArgumentError.new("#{self} has no column '#{column}'")
        end
      end

      def self.__sugar_table : ::SugarORM::Catalog::Table
        ::SugarORM::Catalog::Table.new(
          name: {{ table }},
          columns: [
            {% for column in columns %}
              ::SugarORM::Catalog::Column.new(
                name: {{ column[:name] }},
                {% if column[:codec] %}
                  sql_type: ::SugarORM::Codec.checked_sql_type({{ column[:codec] }}.sql_type),
                  nullable: {{ column[:nullable] }},
                  default: nil,
                {% elsif column[:references] %}
                  sql_type: {{ column[:references] }}.__sugar_primary_sql_type,
                  nullable: {{ column[:nullable] }},
                  default: nil,
                {% else %}
                  sql_type: {{ column[:sql_type] }},
                  nullable: {{ column[:nullable] }},
                  default: {{ column[:default] }},
                {% end %}
                primary: {{ column[:primary] }},
                identity: {{ column[:identity] }},
                renamed_from: {{ column[:renamed_from] }},
              ),
            {% end %}
          ] of ::SugarORM::Catalog::Column,
          indexes: [
            {% for index in indexes %}
              ::SugarORM::Catalog::Index.new(
                name: {{ index[:name] }},
                columns: {{ index[:columns] }} of String,
                unique: {{ index[:unique] }},
                where: {{ index[:where] }},
                gin: {{ index[:gin] ? true : false }},
              ),
            {% end %}
          ] of ::SugarORM::Catalog::Index,
          foreign_keys: __sugar_foreign_keys,
          drops: {{ drops.map(&.[:name]) }} of String,
          checks: __sugar_checks,
        )
      end

      # The CHECK constraints this schema declares, in declaration order.
      def self.__sugar_checks : Array(::SugarORM::Catalog::Check)
        [
          {% for check in checks %}
            ::SugarORM::Catalog::Check.new(
              name: {{ check[:name] }},
              column: {{ check[:column] }},
              min: {{ check[:min] ? "#{check[:min].id}_i64".id : nil }},
              max: {{ check[:max] ? "#{check[:max].id}_i64".id : nil }},
              expression: {{ check[:expression] }},
            ),
          {% end %}
        ] of ::SugarORM::Catalog::Check
      end

      {% for association in associations %}
        {% camel = association[:name].camelcase %}
        {% link = association[:name].id %}
        {% message = "Association '#{link}' of #{@type} was not preloaded; " +
                     "using it would run one query per #{@type} (N+1). " +
                     "Remediation: add .preload(:#{link}) " +
                     "to the query that loaded this #{@type}, " +
                     "e.g. #{@type}.query.preload(:#{link}).find(id)" %}
        {% sentinel = "#{camel.id}NotLoaded".id %}

        # Returned by `#{{ association[:name].id }}` until the association is
        # preloaded. It defines no collection or record methods, so using it
        # fails to compile at the caller's line; the remediation travels in the
        # type's name because macro errors raised while typing a method body
        # lose the caller's location.
        struct {{ camel.id }}NotLoaded(Remediation) < ::SugarORM::NotLoaded
        end

        def {{ association[:name].id }} : {{ sentinel }}(NamedTuple({{ message }}: ::Nil))
          {{ sentinel }}(NamedTuple({{ message }}: ::Nil)).new
        end

        struct ::SugarORM::Loaded(T, L)
          def {{ association[:name].id }}
            \{% if L.keys.map(&.stringify).includes?({{ association[:name] }}) %}
              @loaded[{{ association[:name].id.symbolize }}]
            \{% else %}
              @record.{{ association[:name].id }}
            \{% end %}
          end
        end
      {% end %}

      struct QueryOf(P) < ::SugarORM::Query(::{{ @type }}, P)
        {% signature = columns.map do |column|
             scalar = "::#{column[:scalar].id}"
             sugar = "::#{@type}::SugarType#{column[:name].camelcase.id}"
             closed = "Range(#{scalar.id}, #{scalar.id})"
             open_end = "Range(#{scalar.id}, ::Nil)"
             open_start = "Range(::Nil, #{scalar.id})"
             ranged = %w(Int32 Int64 UUID Float64 Time).includes?(column[:scalar])
             ranged = ranged || column[:references]
             ranges = ranged ? [closed, open_end, open_start] : [] of Nil
             nilable = column[:nullable] ? ["::Nil"] : [] of Nil
             accepted = [scalar, "Array(#{scalar.id})"] + ranges + nilable
             if column[:codec]
               ranges = column[:orderable] ? [
                 "Range(#{sugar.id}, #{sugar.id})",
                 "Range(#{sugar.id}, ::Nil)",
                 "Range(::Nil, #{sugar.id})",
               ] : [] of Nil
               contained = column[:containable] ? ["::SugarORM::Containment"] : [] of Nil
               accepted = [sugar] + ranges + contained + nilable
             else
               negated = ([scalar, "Array(#{scalar.id})"] + ranges).map do |type|
                 "::SugarORM::Not(#{type.id})"
               end
               if column[:nullable]
                 negated << "::SugarORM::Not(::Nil)"
                 negated << "::SugarORM::Not(#{scalar.id} | ::Nil)"
               end
               if ranged
                 negated << "::SugarORM::Over(#{scalar.id})" << "::SugarORM::Under(#{scalar.id})"
               end
               if column[:scalar] == "Int64" || column[:scalar] == "Float64"
                 negated << "::SugarORM::Not(::Int32)" << "::SugarORM::Over(::Int32)"
                 negated << "::SugarORM::Under(::Int32)"
               end
               if column[:scalar] == "String"
                 negated << "::SugarORM::Text" << "::SugarORM::Not(::SugarORM::Text)"
               end
               accepted = accepted + negated
             end
             if bands.any? { |band| band[:column] == column[:name] }
               accepted = accepted + ["::#{@type}::#{column[:name].camelcase.id}Band"]
             end
             unset = "::SugarORM::Unset = ::SugarORM::UNSET"
             "#{column[:name].id} : #{accepted.join(" | ").id} | #{unset.id}"
           end %}
        {% parents = associations.select { |association| association[:kind] == "belongs_to" } %}
        {% parent_params = parents.map do |association|
             subquery = "::SugarORM::Subquery(#{association[:target]})"
             unset = "::SugarORM::Unset = ::SugarORM::UNSET"
             "#{association[:name].id} : #{subquery.id} | ::SugarORM::Not(#{subquery.id}) | " +
               "#{unset.id}"
           end %}
        {% children = associations.select { |association| association[:kind] != "belongs_to" } %}
        # A child query brings only its conditions, so a preload on it fails compilation.
        {% child_params = children.map do |association|
             query = "::SugarORM::Query(#{association[:target]}, ::NamedTuple())"
             subquery = "::SugarORM::Subquery(#{association[:target]})"
             unset = "::SugarORM::Unset = ::SugarORM::UNSET"
             "#{association[:name].id} : #{query.id} | ::SugarORM::Not(#{subquery.id}) | " +
               "#{unset.id}"
           end %}
        {% parameters = signature + parent_params + child_params %}
        {% signature = parameters.join(", ") %}
        {% where_names = columns.map(&.[:name]) + (parents + children).map(&.[:name]) %}
        {% where_forwarded = where_names.map { |name| "#{name.id}: #{name.id}" } %}

        # Keyword conditions, checked against the columns at compile time: a
        # value, an Array (= ANY), a Range, or the literal `nil` (IS NULL). A
        # value that may be nil is refused: it would match the NULL rows
        # whenever it happened to be nil.
        # A containable column that no GIN index serves. Under `-D caramel_check`, which
        # `frappe check` defines, a `where` that passes it `containing` or `not(containing)`
        # resolves to an overload marked deprecated, so the compiler warns at the caller's line.
        {% unserved = columns.select do |column|
             column[:containable] && !indexes.any? do |index|
               index[:gin] && !index[:where] && index[:columns] == [column[:name]]
             end
           end %}
        {% if flag?(:caramel_check) %}
          {% for column in unserved %}
            {% own = "#{column[:name].id} : " %}
            {% required = parameters.map do |parameter|
                 parameter.starts_with?(own) ? own + "::SugarORM::Containment" : parameter
               end %}
            {% hint = "CONTAINS_INDEX no GIN index of #{table.id} holds #{column[:name].id}, " +
                      "so containing reads every row. Remediation: add " +
                      "`index :#{column[:name].id}, gin: true` to #{@type}'s schema." %}
            @[Deprecated({{ hint }})]
            def where(*, {{ required.join(", ").id }})
              __sugar_keywords({{ where_forwarded.join(", ").id }})
            end

            @[Deprecated({{ hint }})]
            def self.where(*, {{ required.join(", ").id }})
              new.__sugar_keywords({{ where_forwarded.join(", ").id }})
            end
          {% end %}
        {% end %}

        # Overloads with equal restrictions resolve in the order they are defined, so this one
        # follows the deprecated ones above.
        def where(*, {{ signature.id }})
          __sugar_keywords({{ where_forwarded.join(", ").id }})
        end

        # The conditions of keyword `where`; public for `where` and its class form only.
        def __sugar_keywords(*, {{ signature.id }})
          __sugar_conditions = [] of ::SugarORM::Condition
          {% for column in columns %}
            {% value = "::#{@type}.__sugar_encode_#{column[:name].id}(#{column[:name].id})" %}
            {% if !column[:codec] && !column[:references] && column[:scalar] == "Int64" %}
              {% value = "::SugarORM::WhereWords.widen(#{value.id}, ::Int64)" %}
            {% elsif !column[:codec] && !column[:references] && column[:scalar] == "Float64" %}
              {% value = "::SugarORM::WhereWords.widen(#{value.id}, ::Float64)" %}
            {% end %}
            unless {{ column[:name].id }}.is_a?(::SugarORM::Unset)
              {% if bands.any? { |band| band[:column] == column[:name] } %}
                if {{ column[:name].id }}.is_a?(::{{ @type }}::{{ column[:name].camelcase.id }}Band)
                  __sugar_conditions << ::SugarORM::Condition.column(
                    {{ column[:name] }}, ::{{ @type }}.__sugar_band_{{ column[:name].id }}(
                      {{ column[:name].id }}
                    )
                  )
                else
                  __sugar_conditions << ::SugarORM::WhereWords.column(
                    {{ column[:name] }}, {{ value.id }}, {{ column[:nullable] ? true : false }}
                  )
                end
              {% else %}
                __sugar_conditions << ::SugarORM::WhereWords.column(
                  {{ column[:name] }}, {{ value.id }}, {{ column[:nullable] ? true : false }}
                )
              {% end %}
            end
          {% end %}
          {% for association in parents %}
            unless {{ association[:name].id }}.is_a?(::SugarORM::Unset)
              __sugar_conditions << ::SugarORM::WhereWords.parent(
                {{ association[:key] }}, {{ association[:name].id }},
                {{ association[:optional] ? true : false }}
              )
            end
          {% end %}
          {% for association in children %}
            unless {{ association[:name].id }}.is_a?(::SugarORM::Unset)
              __sugar_conditions << ::SugarORM::WhereWords.children(
                {{ association[:key] }}, ::{{ @type }}, {{ association[:name].id }}
              )
            end
          {% end %}
          __sugar_checked = __sugar_where(__sugar_conditions)
          {% unless nullable.empty? %}
            __sugar_checked = __sugar_refuse_nilable(
              __sugar_checked, {{ nullable.map(&.[:name].id).join(", ").id }}
            )
          {% end %}
          {% unless documented.empty? %}
            __sugar_checked = __sugar_refuse_document(
              __sugar_checked, {{ documented.map(&.[:name].id).join(", ").id }}
            )
          {% end %}
          __sugar_checked
        end

        def self.where(*, {{ signature.id }})
          new.__sugar_keywords({{ where_forwarded.join(", ").id }})
        end

        {% settable = columns.reject do |column|
             column[:system] || versions.includes?(column[:name])
           end %}
        {% unless settable.empty? %}
          {% update_signature = settable.map do |column|
               type = column[:type]
               if column[:codec]
                 sugar = "::#{@type}::SugarType#{column[:name].camelcase.id}"
                 type = column[:nullable] ? "#{sugar.id} | ::Nil" : sugar
               end
               "#{column[:name].id} : #{type.id} | ::SugarORM::Unset = ::SugarORM::UNSET"
             end.join(", ") %}
          {% update_forwarded = settable.map do |column|
               "#{column[:name].id}: #{column[:name].id}"
             end %}

          # Sets the named fields on every matching row in one UPDATE and returns how many
          # rows it changed. The fields are checked against the columns at compile time; a
          # key, a tenant column, a version or a timestamp is not one of them. The version
          # counts up and `updated_at` is set, as an update's are. No changeset runs, so no
          # validation does: the database's constraints still raise.
          def update_all(*, {{ update_signature.id }}) : ::Int64
            __sugar_changes = {} of ::String => ::SugarORM::Value
            {% for column in settable %}
              unless {{ column[:name].id }}.is_a?(::SugarORM::Unset)
                __sugar_changes[{{ column[:name] }}] =
                  ::{{ @type }}.__sugar_encode_{{ column[:name].id }}({{ column[:name].id }})
              end
            {% end %}
            __sugar_update_all(__sugar_changes)
          end

          def update_all(db : ::SugarORM::Handle, *, {{ update_signature.id }}) : ::Int64
            ::SugarORM::Repo.using(db) { update_all({{ update_forwarded.join(", ").id }}) }
          end
        {% end %}

        {% unless nullable.empty? %}
          {% guarded = nullable.map_with_index do |column, index|
               "#{column[:name].id} : V#{index}"
             end %}
          {% free = nullable.map_with_index { |_column, index| "V#{index}" } %}
          {% arguments = (["query : Q"] + guarded).join(", ") %}
          {% variables = (["Q"] + free).join(", ") %}

          # *query*, or the sentinel of the first column whose value may be nil.
          # A union with Nil is a value that may be nil; Nil alone is the literal.
          private def __sugar_refuse_nilable({{ arguments.id }}) forall {{ variables.id }}
            \{% if false %}
            {% for column, index in nullable %}
              {% name = column[:name].id %}
              {% message = "where(#{name}: value) got a value that may be nil, and nil " +
                           "matches the rows whose #{name} IS NULL. Remediation: pass a " +
                           "value that is never nil, or write where(#{name}: nil) " +
                           "to match those rows" %}
              {% words_message = "where(#{name}: not(value)) got a value that may be nil, and " +
                                 "nil would match the rows whose #{name} IS NOT NULL. " +
                                 "Remediation: pass a value that is never nil, or write " +
                                 "where(#{name}: not(nil)) to match those rows" %}
              \{% elsif V{{ index }}.union? && V{{ index }}.nilable? %}
                ::{{ @type }}::{{ column[:name].camelcase.id }}MayBeNil(
                  NamedTuple({{ message }}: ::Nil)
                ).new
              \{% elsif V{{ index }}.name(generic_args: false) == "SugarORM::Not" &&
                        V{{ index }}.type_vars[0].union? && V{{ index }}.type_vars[0].nilable? %}
                ::{{ @type }}::{{ column[:name].camelcase.id }}MayBeNil(
                  NamedTuple({{ words_message }}: ::Nil)
                ).new
            {% end %}
            \{% else %}
              query
            \{% end %}
          end
        {% end %}

        {% unless documented.empty? %}
          {% checked_arguments = (["query : Q"] + documented.map_with_index do |column, index|
               "#{column[:name].id} : D#{index}"
             end).join(", ") %}
          {% checked_variables = (["Q"] + documented.map_with_index do |_column, index|
               "D#{index}"
             end).join(", ") %}

          # *query*, or the sentinel of the first column whose `containing(document)` names a
          # key its type does not have, or gives a key a value of another JSON kind. A
          # document's nested objects and a Hash or a `JSON::Any` are not checked.
          private def __sugar_refuse_document({{ checked_arguments.id }}) \
            forall {{ checked_variables.id }}
            \{% begin %}
            \{% mismatch = nil %}
            {% for column, index in documented %}
              {% document = column[:codec].type_vars[0] %}
              {% name = column[:name].id %}
              \{% given = D{{ index }} %}
              \{% if !mismatch && given < ::SugarORM::Containment &&
                    given.type_vars[0].name.stringify.starts_with?("NamedTuple(") &&
                    {{ document }}.resolve < ::JSON::Serializable %}
                \{% shape = {{ document }}.resolve %}
                \{% json_kinds = {"String" => "string", "Bool" => "boolean", "Nil" => "null",
                                  "Array" => "array", "JSON::Any" => "any"} %}
                \{% fields = {} of Nil => Nil %}
                \{% for ivar in shape.instance_vars %}
                  \{% field = ivar.annotation(::JSON::Field) %}
                  \{% unless field && field[:ignore] %}
                    \{% renamed = field && field[:key] %}
                    \{% json_name = renamed ? field[:key].id.stringify : ivar.name.stringify %}
                    \{% fields[json_name] = ivar.type %}
                  \{% end %}
                \{% end %}
                \{% for key in given.type_vars[0].keys %}
                  \{% unless mismatch %}
                    \{% wanted = fields[key.stringify] %}
                    \{% if wanted.nil? %}
                      \{% mismatch = "where({{ name }}: containing(…)) names the key '#{key}', " +
                                     "which #{shape} has not. Remediation: name one of its " +
                                     "keys: #{fields.keys.join(", ").id}" %}
                    \{% else %}
                      \{% value = given.type_vars[0][key] %}
                      \{% kinds = (wanted.union? ? wanted.union_types : [wanted]) + [value] %}
                      \{% kinds = kinds.map do |member|
                           named = member.name(generic_args: false).stringify
                           number = named =~ /\A(U?Int|Float)\d+\z/
                           number ? "number" : (json_kinds[named] || "object")
                         end %}
                      \{% kind = kinds.last %}
                      \{% kinds = kinds[0...-1] %}
                      \{% unless kinds.includes?("any") || kind == "any" || kinds.includes?(kind) %}
                        \{% mismatch = "where({{ name }}: containing(…)) gives '#{key}' " +
                                       "#{value}, a JSON #{kind.id}, where #{shape}'s #{key} " +
                                       "is #{wanted}. " +
                                       "Remediation: pass a value of type #{wanted} for '#{key}'" %}
                      \{% end %}
                    \{% end %}
                  \{% end %}
                \{% end %}
                \{% if mismatch %}
                  ::{{ @type }}::{{ column[:name].camelcase.id }}DocumentMismatch(
                    NamedTuple(\{{ mismatch }}: ::Nil)
                  ).new
                \{% end %}
              \{% end %}
            {% end %}
            \{% unless mismatch %}
              query
            \{% end %}
            \{% end %}
          end
        {% end %}

        {% for association in associations %}
          {% camel = association[:name].camelcase %}
          {% preloaded = association[:target] %}
          {% foreign_key = association[:key] %}
          {% model = "::#{@type}" %}
          enum Preload{{ camel.id }}
            {{ camel.id }}
          end

          def preload(association : Preload{{ camel.id }})
            {% if association[:kind] == "has_many" %}
              {% loader = "::SugarORM::HasMany(#{model.id}, #{preloaded}, " +
                          "#{model.id}::PrimaryKey).new(#{foreign_key})" %}
            {% elsif association[:kind] == "has_one" %}
              {% loader = "::SugarORM::HasOne(#{model.id}, #{preloaded}, " +
                          "#{model.id}::PrimaryKey).new(#{foreign_key})" %}
            {% else %}
              {% value = association[:optional] ? "#{preloaded}?" : "#{preloaded}" %}
              {% loader = "::SugarORM::BelongsTo(#{model.id}, #{preloaded}, #{value.id}, " +
                          "#{preloaded}::PrimaryKey).new(#{foreign_key}, &.#{foreign_key.id})" %}
            {% end %}
            QueryOf.new(
              @clauses,
              @preloads.merge({{ association[:name].id }}: {{ loader.id }})
            )
          end

          def self.preload(association : Preload{{ camel.id }})
            new.preload(association)
          end

          {% if association[:kind] != "belongs_to" %}
            {% scoped = association[:kind] == "has_many" ? "HasMany" : "HasOne" %}
            # Preloads only the {{ preloaded }} rows *query* keeps, in its order: its
            # conditions and orders join the one statement the preload runs.
            def preload(association : Preload{{ camel.id }},
                        query : ::SugarORM::Query({{ preloaded }}, NamedTuple()))
              loader = ::SugarORM::{{ scoped.id }}({{ model.id }}, {{ preloaded }},
                {{ model.id }}::PrimaryKey).new({{ foreign_key }}, query.__sugar_preload_scope)
              QueryOf.new(@clauses, @preloads.merge({{ association[:name].id }}: loader))
            end

            def self.preload(association : Preload{{ camel.id }},
                             query : ::SugarORM::Query({{ preloaded }}, NamedTuple()))
              new.preload(association, query)
            end
          {% end %}

          {% if association[:kind] == "belongs_to" %}
            # An INNER JOIN with the rows of {{ preloaded }} that *parent* matches (every row
            # by default): this query keeps the rows whose {{ association[:key].id }} holds
            # one. Tenant scoping applies to both tables.
            def joins(association : Preload{{ camel.id }}) : self
              joins(association, {{ preloaded }}.query)
            end

            def joins(association : Preload{{ camel.id }},
                      parent : ::SugarORM::Query({{ preloaded }}, Q)) : self forall Q
              __sugar_join({{ association[:name].id.stringify }}, {{ foreign_key }}, parent)
            end

            # Orders by *field* of the parent that `joins(:{{ association[:name].id }})` joined.
            def order_by_joined(association : Preload{{ camel.id }},
                                field : {{ preloaded }}::Field,
                                direction : Symbol = :asc) : self
              __sugar_order_by_joined(
                {{ association[:name].id.stringify }},
                {{ preloaded }}.__sugar_column(field),
                direction
              )
            end
          {% end %}
        {% end %}

        {% for column in pageable %}
          {% camel = column[:name].camelcase.id %}
          {% cursor = "::Tuple(#{column[:type].id}, ::#{@type}::PrimaryKey)".id %}
          {% key_name = primary[0] %}
          {% wanted = [column[:name], key_name] %}
          {% wanted = [tenant[:column]] + wanted if tenant %}
          # An index that starts with the tenant column, the field and the key serves the page;
          # so does a unique index of the field alone, where no two rows tie.
          {% served = indexes.any? do |index|
               leads = index[:columns][0...wanted.size] == wanted
               alone = !tenant && index[:unique] && index[:columns] == [column[:name]]
               !index[:where] && (leads || alone)
             end %}
          {% line = "index " + wanted.map { |name| ":#{name.id}" }.join(", ") %}
          # One page of *size* rows in the order of {{ column[:name].id }}, then the primary key,
          # ascending or `direction: :desc`: the rows after the cursor *after*, or just before the
          # cursor *before*, each the `after` or `before` of another page. A cursor is a row's
          # {{ column[:name].id }} and key.
          {% if flag?(:caramel_check) && !served %}
            # `frappe check` defines caramel_check and reports this at each caller's line.
            @[Deprecated({{ "PAGE_INDEX no index of #{table.id} starts with " +
                              wanted.join(", ") + ", so each page sorts the rows it reads. " +
                              "Remediation: add `#{line.id}` to #{@type}'s schema." }})]
          {% end %}
          def page(size : ::Int32,
                   *,
                   by : ::{{ @type }}::PageBy{{ camel }},
                   after : {{ cursor }}? = nil,
                   before : {{ cursor }}? = nil,
                   direction : ::Symbol = :asc)
            __sugar_page_{{ column[:name].id }}(size, after, before, direction)
          end

          {% if flag?(:caramel_check) && !served %}
            @[Deprecated({{ "PAGE_INDEX no index of #{table.id} starts with " +
                              wanted.join(", ") + ", so each page sorts the rows it reads. " +
                              "Remediation: add `#{line.id}` to #{@type}'s schema." }})]
          {% end %}
          def page(db : ::SugarORM::Handle,
                   size : ::Int32,
                   *,
                   by : ::{{ @type }}::PageBy{{ camel }},
                   after : {{ cursor }}? = nil,
                   before : {{ cursor }}? = nil,
                   direction : ::Symbol = :asc)
            ::SugarORM::Repo.using(db) do
              __sugar_page_{{ column[:name].id }}(size, after, before, direction)
            end
          end

          private def __sugar_page_{{ column[:name].id }}(size : ::Int32,
                                                          after : {{ cursor }}?,
                                                          before : {{ cursor }}?,
                                                          direction : ::Symbol)
            stored = ->(cursor : {{ cursor }}) do
              [
                ::{{ @type }}.__sugar_encode_{{ column[:name].id }}(cursor[0]),
                cursor[1],
              ] of ::SugarORM::Value
            end
            __sugar_page([{{ column[:name] }}], after.try(&stored), before.try(&stored),
              direction, size) do |row|
              {row.{{ column[:name].id }}, row.__sugar_primary_value}
            end
          end
        {% end %}
      end

      alias Query = QueryOf(NamedTuple())

      def self.query : Query
        Query.new
      end

      # Permits every non-system field; used by the facade unless the program
      # defines CreateChangeset / UpdateChangeset.
      class DefaultChangeset < ::SugarORM::Changeset(::{{ @type }})
        {% for column in columns %}
          {% unless column[:system] %}
            param {{ column[:name].id }} : {{ column[:declared].id }}
          {% end %}
        {% end %}

        def validate(cs)
          {% for index in indexes %}
            {% if index[:unique] && !index[:tenant] %}
              cs.unique_constraint(:{{ index[:columns][0].id }})
            {% end %}
          {% end %}
          {% for check in checks %}
            {% if check[:column] %}
              cs.check_constraint(:{{ check[:column].id }})
            {% end %}
          {% end %}
        end
      end

      def delete : Bool
        ::SugarORM::Repo.delete(self)
      end

      def delete(db : ::SugarORM::Handle) : Bool
        ::SugarORM::Repo.using(db) { delete }
      end

      macro finished
        {% for association in associations %}
          {% if association[:kind] != "belongs_to" %}
            {% node = association[:node] %}
            {% target = association[:target] %}
            {% written = "#{association[:kind].id} #{association[:name].id}" %}
            {% problem = "#{@type}: `#{written.id} : #{target}` " +
                         "(at #{node.filename.id}:#{node.line_number}) " +
                         "expects the column #{association[:key].id} on #{target}, " +
                         "which does not declare it.\n" +
                         "Remediation: add " +
                         "`belongs_to #{owner_key[0..-4].id} : #{@type}` " +
                         "to #{target}'s schema, or pass `foreign_key: :column`." %}
            \{% target = {{ association[:target] }}.resolve? %}
            \{% fields = target && target.constant(:SUGAR_FIELDS) %}
            \{% unless fields && fields[{{ association[:key] }}] %}
              \{% raise {{ problem }} %}
            \{% end %}
          {% end %}
        {% end %}
        {% if tenant %}
          {% node = tenant[:node] %}
          {% written = "tenant #{tenant[:name].id} : #{tenant[:target]}" %}
          {% at = " (at #{node.filename.id}:#{node.line_number})" %}
          {% subject = "#{@type}: #{written.id}#{at.id}" %}
          {% unschema = subject + " must name a SugarORM schema." %}
          {% nested = subject + " names a tenanted schema; " +
                      "the tenant cannot have a tenant itself." %}
          \{% t = {{ tenant[:target] }}.resolve? %}
          \{% unless t && t < ::SugarORM::Schema %}
            \{% raise {{ unschema }} %}
          \{% end %}
          \{% if t.has_constant?(:SUGAR_TENANT) %}
            \{% raise {{ nested }} %}
          \{% end %}
          {% for key in foreign_keys %}
            {% if key[:on_delete] == "SET NULL" && !key[:tenant] %}
              {% key_node = key[:node] %}
              {% head = "#{@type}: the key #{key[:name].id} " +
                        "(at #{key_node.filename.id}:#{key_node.line_number}) " +
                        "cannot use on_delete: :set_null: it references the tenanted " %}
              {% tail = ", so it also holds #{tenant[:column].id}, which is NOT NULL.\n" +
                        "Remediation: use on_delete: :cascade or :restrict." %}
              \{% referenced = {{ key[:target] }}.resolve? %}
              \{% if referenced && referenced.has_constant?(:SUGAR_TENANT) %}
                \{% raise {{ head }} + "#{referenced}" + {{ tail }} %}
              \{% end %}
            {% end %}
          {% end %}
          \{% tenancy = ::SugarORM::Tenancy %}
          \{% declared = tenancy.has_constant?(:SCHEMA) && tenancy.constant(:SCHEMA) %}
          \{% if declared && t.name.stringify != declared %}
            \{% raise {{ subject }} + " names #{t}, but the routes declare " +
                      "#{declared.id} as the tenant.\nRemediation: name #{declared.id} here." %}
          \{% end %}
        {% end %}
        {% tenant_column = tenant ? tenant[:column] : nil %}
        # The table's foreign keys. A key from a tenanted schema to another
        # tenanted one also matches the tenant column, so a row can only
        # reference a row of its own tenant.
        def self.__sugar_foreign_keys : Array(::SugarORM::Catalog::ForeignKey)
          [
            {% for key in foreign_keys %}
              {% target = key[:target] %}
              {% if tenant && !key[:tenant] %}
                \{% composite = {{ target }}.resolve.has_constant?(:SUGAR_TENANT) %}
              {% else %}
                \{% composite = false %}
              {% end %}
              ::SugarORM::Catalog::ForeignKey.new(
                name: {{ key[:name] }},
                references_table: {{ target }}.__sugar_table_name,
                \{% if composite %}
                  columns: [{{ key[:column] }}, {{ tenant_column }}],
                  references_columns: [
                    {{ target }}.__sugar_primary_key,
                    {{ target }}.__sugar_tenant_column,
                  ],
                \{% else %}
                  columns: [{{ key[:column] }}],
                  references_columns: [{{ target }}.__sugar_primary_key],
                \{% end %}
                on_delete: {{ key[:on_delete] }},
              ),
            {% end %}
          ] of ::SugarORM::Catalog::ForeignKey
        end
        \{% create = @type.has_constant?(:CreateChangeset) %}
        \{% update = @type.has_constant?(:UpdateChangeset) %}
        __sugar_facade(
          \{{ create ? "CreateChangeset".id : "DefaultChangeset".id }},
          \{{ update ? "UpdateChangeset".id : "DefaultChangeset".id }},
        )
      end
    end

    # Generates the facade from the chosen changesets' params, so a facade call
    # with an unknown keyword or a mistyped value fails at the caller's line.
    # :nodoc:
    macro __sugar_facade(create, update)
      {% keywords = {} of Nil => Nil %}
      {% forwards = {} of Nil => Nil %}
      {% unset = " | ::Nil | ::SugarORM::Unset = ::SugarORM::UNSET" %}
      {% for pair in [{"create", create}, {"update", update}] %}
        {% changeset = pair[1].resolve %}
        {% names = changeset.constants.select(&.starts_with?("SUGAR_PARAM_")) %}
        {% params = names.map { |name| changeset.constant(name) } %}
        {% typed = params.map { |param| "#{param[0].id} : #{param[1].id}" + unset } %}
        {% named = params.map { |param| "#{param[0].id}: #{param[0].id}" } %}
        {% keywords[pair[0]] = typed.join(", ") %}
        {% forwards[pair[0]] = named.join(", ") %}
      {% end %}
      {% creating = keywords["create"] %}
      {% updating = keywords["update"] %}
      {% forwarding = forwards["update"] %}
      {% create_alone = creating.empty? ? "".id : "(*, #{creating.id})".id %}
      {% create_after = creating.empty? ? "".id : ", *, #{creating.id}".id %}
      {% update_alone = updating.empty? ? "".id : "(*, #{updating.id})".id %}
      {% update_after = updating.empty? ? "".id : ", *, #{updating.id}".id %}
      {% update_forward = forwarding.empty? ? "".id : ", #{forwarding.id}".id %}
      {% changeset_type = "::SugarORM::Changeset(::#{@type})".id %}

      # Builds {{ create }} and inserts it through the Repo.
      def self.create{{ create_alone }} : {{ changeset_type }}
        ::SugarORM::Repo.insert({{ create }}.new({{ forwards["create"].id }}))
      end

      # Like `create`, but returns the stored record or raises SugarORM::Invalid.
      def self.create!{{ create_alone }} : ::{{ @type }}
        changeset = create({{ forwards["create"].id }})
        raise ::SugarORM::Invalid.new(changeset) unless changeset.saved?
        changeset.record
      end

      def self.create(db : ::SugarORM::Handle{{ create_after }}) : {{ changeset_type }}
        ::SugarORM::Repo.using(db) { create({{ forwards["create"].id }}) }
      end

      def self.create!(db : ::SugarORM::Handle{{ create_after }}) : ::{{ @type }}
        ::SugarORM::Repo.using(db) { create!({{ forwards["create"].id }}) }
      end

      # Builds {{ update }} from this record and updates it through the Repo.
      def update{{ update_alone }} : {{ changeset_type }}
        ::SugarORM::Repo.update({{ update }}.new(self{{ update_forward }}))
      end

      # Like `update`, but returns the stored record or raises SugarORM::Invalid.
      def update!{{ update_alone }} : ::{{ @type }}
        changeset = update({{ forwards["update"].id }})
        raise ::SugarORM::Invalid.new(changeset) unless changeset.saved?
        changeset.record
      end

      def update(db : ::SugarORM::Handle{{ update_after }}) : {{ changeset_type }}
        ::SugarORM::Repo.using(db) { update({{ forwards["update"].id }}) }
      end

      def update!(db : ::SugarORM::Handle{{ update_after }}) : ::{{ @type }}
        ::SugarORM::Repo.using(db) { update!({{ forwards["update"].id }}) }
      end
    end

    # Declares a named, chainable query clause on `T::Query`:
    #
    #     scope active { where(archived: false) }
    #     scope larger_than(seats : Int32) { where("seats > ?", seats) }
    macro scope(declaration, &block)
      {% body = block ? block : (declaration.is_a?(Call) ? declaration.block : nil) %}
      {% plain = declaration.is_a?(Call) && declaration.receiver.is_a?(Nop) %}
      {% typed = plain && declaration.args.all?(&.is_a?(TypeDeclaration)) %}
      {% unless typed && body.is_a?(Block) && declaration.named_args.is_a?(Nop) %}
        {% problem = "scope expects `scope name { where(...) }` " +
                     "or `scope name(arg : Type) { ... }` with typed arguments." %}
        {% declaration_at = "\n  --> #{declaration.filename.id}:" +
                            "#{declaration.line_number}:#{declaration.column_number}" %}
        {% declaration.raise problem + declaration_at %}
      {% end %}
      struct QueryOf(P) < ::SugarORM::Query(::{{ @type }}, P)
        def {{ declaration.name }}({{ declaration.args.splat }})
          {{ body.body }}
        end

        def self.{{ declaration.name }}({{ declaration.args.splat }})
          new.{{ declaration.name }}({{ declaration.args.map(&.var).splat }})
        end
      end
    end
  end
end
