const label: string = context.s('present.ts');
  strings.get('missing.ts.key');
const dynamicKey = `prefix ${strings('present.strings')}`;
function ui(): string { return strings(`present.template`); }
