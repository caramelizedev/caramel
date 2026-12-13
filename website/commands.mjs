import fs from 'node:fs';

// The command reference, read from the sources that define the commands, so
// the published list cannot drift from the release it documents.
const read = path => fs.readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
const escapeHTML = text => text.replace(/[&<>"]/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c]));
const row = (command, description) => `<div class="c-file"><code>${escapeHTML(command)}</code><small>${escapeHTML(description)}</small></div>`;

// What each application binary command does; CommandLine::USAGE lists them.
const APPLICATION = {
  serve: 'Serve HTTP on CARAMEL_SOCKET (with Cold Brew workers unless --no-workers). Reads public/ from CARAMEL_ROOT; refuses to start with pending migrations.',
  work: 'Run Cold Brew workers and schedules without HTTP (--queues, --concurrency, --no-scheduler).',
  seed: 'Load db/seeds.cr into the database.',
  routes: 'Print routes with their actions, contracts, and ingress.',
  schema: 'Print the declared schema as JSON.',
  drift: 'Compare the database to the declared schema; exits 1 on drift.',
  translations: 'List keys each locale still inherits from the default; exits 1 if any are missing.',
  'spec-ids': 'Print declared Caramel::SpecIds.declare IDs, one per line.',
  migrate: 'Lint and apply pending migrations (--dev-override relaxes lint in development).',
  lint: 'Lint pending migrations without applying them (--dev-override relaxes lint in development).',
  ops: 'Query the running app over its ops socket (status, tail, errors, traces, metrics, debug tokens, console).',
  jobs: 'Inspect or retry Cold Brew queues via DATABASE_URL; unknown lists queued job classes missing from this binary.',
  db: 'diagnose reports DB health (connections, locks, cache hits, slow SQL); roles prints SQL to create DB roles.',
  insights: 'Show recorded per-minute latency history (requires caramel/crema/recorder).',
  commands: 'Print custom commands registered on the binary, one per line.',
};

// Frappé's commands: each `Command.new` in Commands::TABLE, with adjacent
// string literals joined and the constants it interpolates resolved.
export function frappeCommands() {
  const source = read('src/frappe/commands.cr');
  const start = source.indexOf('TABLE = [');
  const table = source.slice(start, source.indexOf('\n    ]\n', start));
  const constants = {
    MODE: source.match(/MODE = "([^"]+)"/)[1],
    'Latte::Postgres::MAX_TEST_WORKERS': read('src/latte/postgres.cr').match(/MAX_TEST_WORKERS\s*=\s*(\d+)/)[1],
  };
  const commands = [];
  for (let at = table.indexOf('Command.new('); at !== -1; at = table.indexOf('Command.new(', at)) {
    const args = [{strings: [], rest: ''}];
    let depth = 0;
    let i = at + 'Command.new('.length;
    for (; i < table.length; i++) {
      const c = table[i];
      if (c === '"') {
        let value = '';
        for (i++; table[i] !== '"'; i++) {
          if (table[i] === '\\') { value += table[++i]; continue; }
          if (table.startsWith('#{', i)) {
            const end = table.indexOf('}', i);
            const name = table.slice(i + 2, end);
            if (!(name in constants)) throw new Error(`commands.cr interpolates ${name}; teach website/commands.mjs its value`);
            value += constants[name];
            i = end;
            continue;
          }
          value += table[i];
        }
        args.at(-1).strings.push(value);
      } else if (c === '(') depth++;
      else if (c === ')' && depth-- === 0) break;
      else if (c === ',' && depth === 0) args.push({strings: [], rest: ''});
      else args.at(-1).rest += c;
    }
    at = i;
    const [syntax, description, ...options] = args.filter(arg => arg.strings.length || arg.rest.trim());
    const option = name => options.find(arg => arg.rest.trim().startsWith(`${name}:`));
    commands.push({
      syntax: `frappe ${syntax.strings.join('')}`,
      description: description.strings.join(''),
      anywhere: /false/.test(option('project')?.rest ?? ''),
      deprecated: option('deprecated')?.strings.join(''),
    });
  }
  if (commands.length === 0) throw new Error('No commands found in src/frappe/commands.cr');
  return commands;
}

// The commands Crema registers with Crema.command: each `command("name", "syntax")`
// in core_commands.cr, except that the recorder's own usage line replaces the
// stub for `insights`.
function registeredCommands() {
  const source = read('src/caramel/crema/core_commands.cr');
  const recorder = read('src/caramel/crema/recorder/insights.cr').match(/USAGE\s*=\s*"([^"]+)"/);
  if (!recorder) throw new Error('src/caramel/crema/recorder/insights.cr has no USAGE');
  const commands = [...source.matchAll(/command\("(\w+)",\s*((?:"[^"]*"\s*\\?\s*)+)\)\s*do/g)].map(([, name, strings]) => ({
    name,
    syntax: name === 'insights' ? recorder[1] : [...strings.matchAll(/"([^"]*)"/g)].map(([, part]) => part).join(''),
  }));
  if (commands.length === 0) throw new Error('No Crema commands found in src/caramel/crema/core_commands.cr');
  return commands;
}

// The application binary's commands: CommandLine::USAGE, then Crema's.
export function applicationCommands() {
  const source = read('src/caramel/command_line.cr');
  const usage = source.slice(source.indexOf('USAGE = ['), source.indexOf('].join', source.indexOf('USAGE = [')));
  const commands = [...usage.matchAll(/"([^"]+)"/g)].map(([, syntax]) => ({name: syntax.split(' ')[0], syntax}))
    .concat(registeredCommands());
  return commands.map(({name, syntax}) => {
    if (!APPLICATION[name]) throw new Error(`Describe the application command ${name} in website/commands.mjs`);
    return {syntax: `APP ${syntax}`, description: APPLICATION[name]};
  });
}

// Latte's commands, from the help text src/latte.cr prints.
export function latteCommands() {
  const source = read('src/latte.cr');
  const start = source.indexOf('puts <<-TEXT', source.indexOf('when ["--help"]'));
  const text = source.slice(source.indexOf('\n', start) + 1, source.indexOf('\n      TEXT', start))
    .replace(/ \\\n\s*/g, ' ');
  const commands = [...text.matchAll(/^ {8}(\S+(?: \S+)*?) {2,}(\S.*)$/gm)]
    .map(([, command, description]) => ({syntax: `latte ${command}`, description}));
  if (commands.length === 0) throw new Error('No commands found in src/latte.cr');
  return commands;
}

// The rows of one list on the commands page.
export function commandRows(kind) {
  const commands = {frappe: frappeCommands, app: applicationCommands, latte: latteCommands}[kind]();
  return commands.map(command => {
    let description = command.description;
    if (command.anywhere) description += ' Works outside an application.';
    if (command.deprecated) description += ` Deprecated: ${command.deprecated}`;
    return row(command.syntax, description);
  }).join('');
}
