// Loads the converter page's CORE section (pure functions) into a Node module scope.
const fs = require('fs');
const html = fs.readFileSync(__dirname + '/../ForeverArcade ROM Converter.html', 'utf8');
const core = html.split('// BEGIN CORE')[1].split('\n').slice(1).join('\n').split('// END CORE')[0];
module.exports = new Function(core + `
  const out = {};
  for (const n of ${JSON.stringify(Array.from(new Set(core.match(/(?:^|\n)(?:function|const|let) +([A-Za-z_$][\w$]*)/g)
    .map(s => s.trim().split(/ +/)[1]))))}) { try { out[n] = eval(n); } catch (e) {} }
  return out;`)();
