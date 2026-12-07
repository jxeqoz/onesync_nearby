const fs = require('fs');
const path = require('path');
const { lua, lauxlib, lualib, to_luastring } = require('fengari');

const root = path.join(__dirname, '..');
const read = (file) => fs.readFileSync(file, 'utf8');

const suites = [
  { mode: 'on', file: 'onesync_on.lua' },
  { mode: 'legacy', file: 'onesync_legacy.lua' },
  { mode: 'off', file: 'onesync_off.lua' },
];

function getInteger(L, name) {
  lua.lua_getglobal(L, to_luastring(name));
  const value = lua.lua_tointeger(L, -1);
  lua.lua_pop(L, 1);
  return value;
}

let totalPasses = 0;
let totalFailures = 0;

for (const suite of suites) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);

  const chunks = [
    ['mode', `ONESYNC_MODE = ${JSON.stringify(suite.mode)}`],
    ['tests/harness.lua', read(path.join(__dirname, 'harness.lua'))],
    ['server/main.lua', read(path.join(root, 'server', 'main.lua'))],
    [`tests/${suite.file}`, read(path.join(__dirname, suite.file))],
  ];

  console.log(`onesync ${suite.mode}`);

  for (const [name, source] of chunks) {
    const loaded = lauxlib.luaL_loadbuffer(L, to_luastring(source), null, to_luastring(`@${name}`));

    if (loaded !== lua.LUA_OK || lua.lua_pcall(L, 0, 0, 0) !== lua.LUA_OK) {
      console.error(`  error in ${name}: ${lua.lua_tojsstring(L, -1)}`);
      process.exit(1);
    }
  }

  const passes = getInteger(L, 'passes');
  const failures = getInteger(L, 'failures');

  console.log(`  ${passes} passed, ${failures} failed`);

  totalPasses += passes;
  totalFailures += failures;
}

console.log(`\n${totalPasses} passed, ${totalFailures} failed`);
process.exit(totalFailures === 0 ? 0 : 1);
