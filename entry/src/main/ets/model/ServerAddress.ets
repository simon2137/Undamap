/**
 * ServerAddress.ets - "localhost", "host:5201", "[fe80::1]:5201" and the
 * rules around the speed test server. Ported from src/lib/measurement-mode.ts.
 */
import { DEFAULT_IPERF_PORT } from './Defaults';
import { fill, t } from '../common/I18n';
import { SurveyPoint } from './Types';

export interface ServerAddress {
  host: string;
  /** null when the address doesn't name one (iperf3 then uses 5201) */
  port: number | null;
}

/** A dotted IPv4 address, each part 0 to 255 without leading zeros. */
export function isIPv4(text: string): boolean {
  const parts: string[] = text.split('.');
  if (parts.length !== 4) {
    return false;
  }
  for (const p of parts) {
    if (!/^(0|[1-9]\d{0,2})$/.test(p) || Number(p) > 255) {
      return false;
    }
  }
  return true;
}

/** An IPv6 address, optionally with a zone ("fe80::1%en0"). No brackets. */
export function isIPv6(text: string): boolean {
  const parts: string[] = text.split('%');
  if (parts.length > 2) {
    return false;
  }
  if (parts.length === 2 && !/^[A-Za-z0-9._-]+$/.test(parts[1])) {
    return false;
  }
  const address: string = parts[0];
  const halves: string[] = address.split('::');
  if (halves.length > 2) {
    return false;
  }
  const all: string[] = [];
  for (const half of halves) {
    if (half === '') {
      continue;
    }
    for (const group of half.split(':')) {
      all.push(group);
    }
  }
  let count: number = all.length;
  if (all.length > 0) {
    const last: string = all[all.length - 1];
    if (last.indexOf('.') !== -1) {
      if (!isIPv4(last)) {
        return false;
      }
      all.pop();
      count++;
    }
  }
  for (const g of all) {
    if (!/^[0-9A-Fa-f]{1,4}$/.test(g)) {
      return false;
    }
  }
  return halves.length === 2 ? count <= 7 : count === 8;
}

/** A host name (RFC 1123) that isn't all digits and dots. */
export function isHostName(text: string): boolean {
  const name: string = text.endsWith('.') ? text.substring(0, text.length - 1) : text;
  if (name === '' || name.length > 253 || /^[\d.]+$/.test(name)) {
    return false;
  }
  for (const label of name.split('.')) {
    if (!/^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(label)) {
      return false;
    }
  }
  return true;
}

function isHost(host: string): boolean {
  return isIPv4(host) || isHostName(host) || isIPv6(host);
}

/** Split "host", "host:port", "[v6]:port" or a bare IPv6 into host and port. */
export function parseServerAddress(address: string): ServerAddress | null {
  const a: string = (address !== undefined && address !== null ? address : '').trim();
  if (a === '') {
    return null;
  }
  if (a.startsWith('[')) {
    const close: number = a.indexOf(']');
    if (close === -1) {
      return null;
    }
    const host: string = a.substring(1, close);
    if (!isIPv6(host)) {
      return null;
    }
    const rest: string = a.substring(close + 1);
    if (rest === '') {
      return { host: host, port: null };
    }
    if (!rest.startsWith(':')) {
      return null;
    }
    const port: number | null = parsePort(rest.substring(1));
    if (port === null && rest.substring(1) !== '') {
      return null;
    }
    return { host: host, port: port };
  }
  const colons: number = a.split(':').length - 1;
  if (colons >= 2) {
    return isIPv6(a) ? { host: a, port: null } : null;
  }
  if (colons === 1) {
    const idx: number = a.indexOf(':');
    const host: string = a.substring(0, idx);
    const portText: string = a.substring(idx + 1);
    const port: number | null = parsePort(portText);
    if (!isHost(host) || port === null) {
      return null;
    }
    return { host: host, port: port };
  }
  return isHost(a) ? { host: a, port: null } : null;
}

function parsePort(text: string): number | null {
  if (!/^\d{1,5}$/.test(text)) {
    return null;
  }
  const n: number = Number(text);
  return n >= 1 && n <= 65535 ? n : null;
}

/** "host:port" for messages, with brackets around IPv6 hosts. */
export function formatServerAddress(address: ServerAddress): string {
  const host: string = address.host.indexOf(':') !== -1 ? `[${address.host}]` : address.host;
  const port: number = address.port === null ? DEFAULT_IPERF_PORT : address.port;
  return `${host}:${port}`;
}

export function badAddressReason(address: string): string {
  const trimmed: string = address !== undefined && address !== null ? address.trim() : '';
  if (trimmed !== '') {
    return fill(t('"{address}" is not a valid speed test server address. Use a host name or IP address, optionally followed by :port.'),
      { 'address': trimmed });
  }
  return t('No speed test server is set.');
}

export function unreachableReason(address: string): string {
  const parsed: ServerAddress | null = parseServerAddress(address);
  const where: string = parsed !== null ? formatServerAddress(parsed) : address.trim();
  return fill(t("Can't reach the speed test server at {address}. Check that iperf3 -s is running there and that no firewall blocks the port."),
    { 'address': where });
}

/** Did this point get a speed reading? A test that ran counts, even at 0. */
export function hasSpeedData(point: SurveyPoint): boolean {
  const d = point.iperfData;
  if (d === null || d === undefined) {
    return false;
  }
  return d.tcpDownload !== null || d.tcpUpload !== null ||
    d.udpDownload !== null || d.udpUpload !== null;
}