/**
 * IperfCommands.ets - the extra iperf3 options per test, the argument list
 * the app builds itself, and the migration of the pre-0.8 command templates.
 * Ported from src/lib/iperfUtils.ts.
 */
import { IperfCommands } from './Types';
import { fill, t } from '../common/I18n';

/** What each option does that the app itself decides. */
const MANAGED_NAMES: string[] = [
  '-c', '--client',
  '-p', '--port',
  '-t', '--time',
  '-J', '--json',
  '-R', '--reverse',
  '-u', '--udp',
  '-s', '--server',
];

function managedReason(name: string): string {
  switch (name) {
    case '-c':
    case '--client':
      return t('the server, from Settings');
    case '-p':
    case '--port':
      return t('the port, from the server address');
    case '-t':
    case '--time':
      return t('the test duration, from Settings');
    case '-J':
    case '--json':
      return t('the JSON output the app reads');
    case '-R':
    case '--reverse':
      return t('download or upload, by test');
    case '-u':
    case '--udp':
      return t('TCP or UDP, by test');
    case '-s':
    case '--server':
      return t('server mode');
    default:
      return '';
  }
}

/** The option name of an argument, or "" when it isn't an option. */
export function iperfOptionName(arg: string): string {
  if (arg.startsWith('--')) {
    const eq: number = arg.indexOf('=');
    return eq === -1 ? arg : arg.substring(0, eq);
  }
  if (arg.length >= 2 && arg.charAt(0) === '-' && /^[A-Za-z]$/.test(arg.charAt(1))) {
    return arg.substring(0, 2);
  }
  return '';
}

/** Why these extra options can't be used, or "" when they can. */
export function iperfArgsProblem(args: string[]): string {
  if (args.length > 40) {
    return t('has too many options');
  }
  for (const arg of args) {
    if (arg.length > 200) {
      return t('has an option that is too long');
    }
    if (arg.indexOf('\u0000') !== -1 || arg.indexOf('\r') !== -1 || arg.indexOf('\n') !== -1) {
      return t('has a line break in an option');
    }
  }
  for (const arg of args) {
    const name: string = iperfOptionName(arg);
    if (name.length > 0 && MANAGED_NAMES.indexOf(name) !== -1) {
      return fill(t('sets {name} ({reason}), which the app sets itself'),
        { 'name': name, 'reason': managedReason(name) });
    }
  }
  return '';
}

/**
 * The argument list for one test:
 *   iperf3 -c <server> [-p <port>] -t <duration> [-R] [-u] <extra...> -J
 */
export function iperfArgs(
  test: string,
  host: string,
  port: string,
  duration: number,
  extra: string[],
): string[] {
  const args: string[] = ['-c', host];
  if (port.length > 0) {
    args.push('-p');
    args.push(port);
  }
  args.push('-t');
  args.push(String(duration));
  if (test.endsWith('Download')) {
    args.push('-R');
  }
  if (test.startsWith('udp')) {
    args.push('-u');
  }
  for (const e of extra) {
    args.push(e);
  }
  args.push('-J');
  return args;
}

/** The display form's fixed part, split around the extra options. */
export function iperfFixedPart(test: string, server: string, duration: number): string[] {
  let before: string = `iperf3 -c ${server} -t ${duration}`;
  if (test.endsWith('Download')) {
    before += ' -R';
  }
  if (test.startsWith('udp')) {
    before += ' -u';
  }
  return [before, '-J'];
}

/** Split an options string the way the Settings field reads it. */
export function splitArgs(text: string): string[] | null {
  const out: string[] = [];
  let current: string = '';
  let quote: string = '';
  let inArg: boolean = false;
  for (let i = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (quote !== '') {
      if (ch === quote) {
        quote = '';
      } else {
        current += ch;
      }
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
      inArg = true;
      continue;
    }
    if (ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r') {
      if (inArg) {
        out.push(current);
        current = '';
        inArg = false;
      }
      continue;
    }
    current += ch;
    inArg = true;
  }
  if (quote !== '') {
    return null;
  }
  if (inArg) {
    out.push(current);
  }
  return out;
}

/** Render arguments as the Settings field shows them. */
export function formatArgs(args: string[]): string {
  const parts: string[] = [];
  for (const arg of args) {
    const needsQuote: boolean =
      arg === '' || /[\s"']/.test(arg);
    if (!needsQuote) {
      parts.push(arg);
    } else if (arg.indexOf('"') !== -1) {
      parts.push(`'${arg}'`);
    } else {
      parts.push(`"${arg}"`);
    }
  }
  return parts.join(' ');
}

export interface MigratedTemplate {
  args: string[] | null;
  reason: string;
}

/**
 * Turn a pre-0.8 command template ("iperf3 -c {server} -t {duration} -J")
 * into its extra options. Shell syntax, another program or an option the
 * app sets itself makes it unusable.
 */
export function migrateIperfTemplate(template: string): MigratedTemplate {
  const text: string = template.trim();
  const withoutPlaceholders: string = text
    .replace('{server}', '')
    .replace('{port}', '')
    .replace('{duration}', '');
  const shellSyntax: RegExp = /[|&;<>()$`\\*?\[\]{}~!#\n]/;
  if (shellSyntax.test(withoutPlaceholders) || text.indexOf('"') !== -1 || text.indexOf("'") !== -1) {
    return { args: null, reason: 'it contains shell syntax' };
  }
  const tokens: string[] = text.split(/\s+/).filter((t: string): boolean => t.length > 0);
  if (tokens.length === 0) {
    return { args: null, reason: 'it has no {server}' };
  }
  const program: string = tokens[0];
  if (!/(^|[/\\])iperf3(\.exe)?$/i.test(program)) {
    return { args: null, reason: `it runs "${program}", not iperf3` };
  }
  let hasServer: boolean = false;
  for (const t of tokens) {
    if (t === '{server}') {
      hasServer = true;
    }
  }
  if (!hasServer) {
    return { args: null, reason: 'it has no {server}' };
  }
  const kept: string[] = [];
  let i: number = 1;
  while (i < tokens.length) {
    const t: string = tokens[i];
    if (t === '{server}' || t === '{port}' || t === '{duration}') {
      i++;
      continue;
    }
    if (t === '-c' || t === '--client' || t === '-p' || t === '--port' || t === '-t' || t === '--time') {
      const placeholder: string =
        t === '-c' || t === '--client' ? '{server}'
          : t === '-p' || t === '--port' ? '{port}' : '{duration}';
      const next: string = i + 1 < tokens.length ? tokens[i + 1] : '';
      if (next !== placeholder) {
        const shown: string = `${t} ${next}`.trim();
        return { args: null, reason: `it sets ${shown} itself` };
      }
      i += 2;
      continue;
    }
    if (t === '-J' || t === '--json' || t === '-R' || t === '--reverse' ||
      t === '-u' || t === '--udp') {
      i++;
      continue;
    }
    kept.push(t);
    i++;
  }
  const problem: string = iperfArgsProblem(kept);
  if (problem.length > 0) {
    return { args: null, reason: `it ${problem}` };
  }
  return { args: kept, reason: '' };
}

/** The four tests, in the order the app always uses. */
export const IPERF_TEST_KEYS: string[] = ['tcpDownload', 'tcpUpload', 'udpDownload', 'udpUpload'];

export function emptyIperfCommands(): IperfCommands {
  const c: IperfCommands = {
    tcpDownload: [],
    tcpUpload: [],
    udpDownload: [],
    udpUpload: [],
  };
  return c;
}
