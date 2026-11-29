/**
 * NearbyNetworks.ets - the access points a measurement heard when the
 * survey scans all access points (Settings), and the heat maps made from
 * them. Ported from src/lib/nearby-networks.ts.
 *
 * The connection's own reading says how well the device hears the one
 * access point it chose. A scan hears every access point in range, on every
 * band, so it shows what each of them covers. Each point keeps its scan in
 * `nearby`; a point without one was measured with scanning off.
 *
 * A scanned map shows, at each point, the strongest signal of the access
 * points it includes. A point whose scan heard none of them counts as 0%
 * (it listened and heard nothing); a point without a scan is left out.
 *
 * Pure functions: no IO, safe to call from build().
 */
import { NearbyNetwork, SurveyPoint, WifiResults } from './Types';
import {
  formatMacAddress,
  isValidMacAddress,
  normalizeMacAddress,
} from './Format';

/**
 * A scan as a point stores it: one entry per access point radio (BSSID),
 * strongest first, without what only the connection knows (tx rate, noise).
 * Entries without a BSSID can't be told apart and are left out.
 */
export function toNearbyNetworks(scan: WifiResults[]): NearbyNetwork[] {
  const byBssid: Map<string, NearbyNetwork> = new Map<string, NearbyNetwork>();
  for (const w of scan) {
    if (w.bssid === '' || !isValidMacAddress(w.bssid)) {
      continue;
    }
    if (!Number.isFinite(w.signalStrength) || w.signalStrength <= 0) {
      continue;
    }
    const bssid: string = normalizeMacAddress(w.bssid);
    const seen: NearbyNetwork | undefined = byBssid.get(bssid);
    if (seen !== undefined && seen.signalStrength >= w.signalStrength) {
      continue;
    }
    byBssid.set(bssid, {
      ssid: w.ssid,
      bssid: bssid,
      rssi: w.rssi,
      signalStrength: w.signalStrength,
      channel: w.channel,
      band: w.band,
      channelWidth: w.channelWidth,
    });
  }
  const out: NearbyNetwork[] = [];
  byBssid.forEach((value: NearbyNetwork): void => {
    out.push(value);
  });
  out.sort((a: NearbyNetwork, b: NearbyNetwork): number => b.signalStrength - a.signalStrength);
  return out;
}

/** Does any point have a scan? */
export function hasScans(points: SurveyPoint[]): boolean {
  for (const p of points) {
    if (p.nearby !== undefined) {
      return true;
    }
  }
  return false;
}

/** One access point radio, over all of a survey's scans. */
export interface ScannedAccessPoint {
  bssid: string;
  ssid: string;
  /** GHz: 2.4, 5 or 6 (0 if the system did not say) */
  band: number;
  /** every channel it was heard on, in order */
  channels: number[];
  /** the strongest signal any point heard from it, percent */
  strongest: number;
  /** the point that heard it best: the closest we know to where it is */
  strongestPointId: string;
  /** how many points heard it */
  heardAt: number;
}

/** One network (SSID) with its access points, strongest first. */
export interface ScannedNetwork {
  /** "" for networks that hide their name */
  ssid: string;
  strongest: number;
  accessPoints: ScannedAccessPoint[];
}

/** The builder state of one radio while the surveys' scans are collected. */
interface FoundRadio {
  bssid: string;
  ssid: string;
  band: number;
  seen: number[];
  strongest: number;
  strongestPointId: string;
  heardAt: number;
}

/**
 * Every network the survey's scans heard: strongest first, unnamed last.
 * Disabled points count too, so switching one off doesn't change the list.
 */
export function scannedNetworks(points: SurveyPoint[]): ScannedNetwork[] {
  const found: Map<string, FoundRadio> = new Map<string, FoundRadio>();
  for (const point of points) {
    const list: NearbyNetwork[] = point.nearby === undefined ? [] : point.nearby;
    for (const n of list) {
      let ap: FoundRadio | undefined = found.get(n.bssid);
      if (ap === undefined) {
        ap = {
          bssid: n.bssid,
          ssid: n.ssid,
          band: n.band,
          seen: [],
          strongest: 0,
          strongestPointId: point.id,
          heardAt: 0,
        };
        found.set(n.bssid, ap);
      }
      ap.heardAt++;
      if (n.channel !== 0 && ap.seen.indexOf(n.channel) === -1) {
        ap.seen.push(n.channel);
      }
      // a hidden network's name can show up in a later scan
      if (ap.ssid === '' && n.ssid !== '') {
        ap.ssid = n.ssid;
      }
      if (n.signalStrength > ap.strongest) {
        ap.strongest = n.signalStrength;
        ap.strongestPointId = point.id;
      }
    }
  }
  const networks: Map<string, ScannedNetwork> = new Map<string, ScannedNetwork>();
  found.forEach((radio: FoundRadio): void => {
    const ap: ScannedAccessPoint = {
      bssid: radio.bssid,
      ssid: radio.ssid,
      band: radio.band,
      channels: radio.seen.slice().sort((a: number, b: number): number => a - b),
      strongest: radio.strongest,
      strongestPointId: radio.strongestPointId,
      heardAt: radio.heardAt,
    };
    let network: ScannedNetwork | undefined = networks.get(ap.ssid);
    if (network === undefined) {
      network = { ssid: ap.ssid, strongest: 0, accessPoints: [] };
      networks.set(ap.ssid, network);
    }
    network.accessPoints.push(ap);
    network.strongest = Math.max(network.strongest, ap.strongest);
  });
  const out: ScannedNetwork[] = [];
  networks.forEach((network: ScannedNetwork): void => {
    network.accessPoints.sort((a: ScannedAccessPoint, b: ScannedAccessPoint): number =>
      b.strongest - a.strongest || a.bssid.localeCompare(b.bssid));
    out.push(network);
  });
  out.sort((a: ScannedNetwork, b: ScannedNetwork): number => {
    const unnamed: number = (a.ssid === '' ? 1 : 0) - (b.ssid === '' ? 1 : 0);
    if (unnamed !== 0) {
      return unnamed;
    }
    if (b.strongest !== a.strongest) {
      return b.strongest - a.strongest;
    }
    return a.ssid.localeCompare(b.ssid);
  });
  return out;
}

/**
 * The network to show first: the one most points were connected to, if the
 * scans heard it, else the strongest one. undefined without scans.
 */
export function ownNetwork(
  points: SurveyPoint[],
  networks: ScannedNetwork[],
): string | undefined {
  const counts: Map<string, number> = new Map<string, number>();
  for (const p of points) {
    const ssid: string = p.wifiData.ssid;
    if (ssid !== '') {
      const seen: number | undefined = counts.get(ssid);
      counts.set(ssid, seen === undefined ? 1 : seen + 1);
    }
  }
  // the most-connected name the scans actually heard
  const names: string[] = [];
  counts.forEach((count: number, ssid: string): void => {
    names.push(ssid);
  });
  names.sort((a: string, b: string): number => {
    const ca: number = counts.get(a) === undefined ? 0 : counts.get(a) as number;
    const cb: number = counts.get(b) === undefined ? 0 : counts.get(b) as number;
    return cb - ca;
  });
  for (const ssid of names) {
    for (const n of networks) {
      if (n.ssid === ssid) {
        return ssid;
      }
    }
  }
  return networks.length > 0 ? networks[0].ssid : undefined;
}

/**
 * How a network's scanned signal is split into maps: the best of all its
 * access points, one map per band, or one per access point.
 */
export const SCAN_SPLITS: string[] = ['best', 'band', 'accessPoint'];

/** One scanned map. */
export interface ScanMapSpec {
  /** unique within the network and split */
  id: string;
  /** what it shows: "Home", "Home, 5 GHz", "Living room" */
  label: string;
  /** the access points (BSSIDs) it takes the strongest of */
  include: string[];
}

/** "Home", or "(no name)" for a hidden network. */
export function networkName(ssid: string): string {
  return ssid === '' ? '(no name)' : ssid;
}

/** "5 GHz 9E-05-D6-96-E8-30": an access point radio nobody has named. */
export function radioLabel(bssid: string, band: number): string {
  const mac: string = formatMacAddress(bssid);
  return band !== 0 ? `${band} GHz ${mac}` : mac;
}

/**
 * The maps for one network. Per access point, the radios that share an
 * access point name (a marker, or Settings > Access point names) are one
 * map; a radio without a name is its own, labelled with band and address.
 *
 * `apName` is the caller's lookup (Format.apNameFor, over the survey's
 * access point names and markers), passed in because ArkTS has no
 * defaulted function parameters here.
 */
export function scanMapSpecs(
  network: ScannedNetwork | undefined,
  split: string,
  apName: (bssid: string) => string | undefined,
): ScanMapSpec[] {
  const out: ScanMapSpec[] = [];
  if (network === undefined) {
    return out;
  }
  const name: string = networkName(network.ssid);
  const specs: Map<string, ScanMapSpec> = new Map<string, ScanMapSpec>();
  const add = (id: string, label: string, bssid: string): void => {
    let spec: ScanMapSpec | undefined = specs.get(id);
    if (spec === undefined) {
      spec = { id: id, label: label, include: [] };
      specs.set(id, spec);
    }
    if (spec.include.indexOf(bssid) === -1) {
      spec.include.push(bssid);
    }
  };
  const aps: ScannedAccessPoint[] = split === 'band'
    ? network.accessPoints.slice().sort((a: ScannedAccessPoint, b: ScannedAccessPoint): number =>
      a.band - b.band)
    : network.accessPoints;
  for (const ap of aps) {
    if (split === 'best') {
      add('best', name, ap.bssid);
    } else if (split === 'band') {
      add(
        `band-${ap.band}`,
        ap.band !== 0 ? `${name}, ${ap.band} GHz` : `${name}, band unknown`,
        ap.bssid,
      );
    } else {
      const named: string | undefined = apName(ap.bssid);
      if (named !== undefined && named !== '') {
        add(`name-${named}`, named, ap.bssid);
      } else {
        add(`ap-${ap.bssid}`, radioLabel(ap.bssid, ap.band), ap.bssid);
      }
    }
  }
  specs.forEach((spec: ScanMapSpec): void => {
    out.push(spec);
  });
  return out;
}

/**
 * The value a point gives a scanned map: the strongest signal (percent) of
 * the access points in `include`, 0 if its scan heard none of them, or null
 * if the point has no scan.
 */
export function scanValue(point: SurveyPoint, include: string[]): number | null {
  if (point.nearby === undefined) {
    return null;
  }
  let best: number = 0;
  for (const n of point.nearby) {
    if (include.indexOf(n.bssid) !== -1) {
      best = Math.max(best, n.signalStrength);
    }
  }
  return best;
}

/** The BSSIDs a scan heard at one point, strongest first. */
export function nearbyBssids(point: SurveyPoint): string[] {
  const out: string[] = [];
  if (point.nearby === undefined) {
    return out;
  }
  for (const n of point.nearby) {
    out.push(n.bssid);
  }
  return out;
}
