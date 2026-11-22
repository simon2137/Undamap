/**
 * Csv.ets - the survey as CSV, exactly as the web app exports it.
 * Ported from src/lib/exportCsv.ts (25 columns, same order and formatting).
 */
import { ApMapping, IperfTestProperty, SurveyPoint } from './Types';
import { apNameFor } from './Format';
import { snrOf, validNoise } from './Format';

const HEADER: string[] = [
  'id',
  'label',
  'enabled',
  'x',
  'y',
  'signal_percent',
  'rssi_dbm',
  'noise_dbm',
  'snr_db',
  'ssid',
  'bssid',
  'access_point',
  'channel',
  'band_ghz',
  'channel_width_mhz',
  'tx_rate_mbps',
  'phy_mode',
  'security',
  'tcp_download_mbps',
  'tcp_upload_mbps',
  'udp_download_mbps',
  'udp_upload_mbps',
  'udp_download_jitter_ms',
  'udp_download_lost_packets',
  'measured_at',
];

/** Quote a cell only when it contains a quote, a comma or a line feed. */
function csvCell(value: string): string {
  if (value.indexOf('"') !== -1 || value.indexOf(',') !== -1 || value.indexOf('\n') !== -1) {
    return `"${value.replace(/"/g, '""')}"`;
  }
  return value;
}

function known(n: number): string {
  return n ? String(n) : '';
}

function mbps(test: IperfTestProperty | null): string {
  if (test === null) {
    return '';
  }
  return String(Math.round(test.bitsPerSecond / 1e6 * 100) / 100);
}

/** The survey points as CSV: a header line, one line per point, trailing LF. */
export function surveyPointsToCsv(points: SurveyPoint[], apMapping: ApMapping[]): string {
  const rows: string[] = [];
  rows.push(HEADER.join(','));
  for (const p of points) {
    const w = p.wifiData;
    const i = p.iperfData;
    const apName: string | undefined = apNameFor(w.bssid, apMapping);
    const snr: number | null = snrOf(w);
    const noise: number | null = validNoise(w.noise);
    const cells: string[] = [
      p.id,
      p.label !== undefined ? p.label : '',
      p.isEnabled ? 'yes' : 'no',
      String(p.x),
      String(p.y),
      String(w.signalStrength),
      String(w.rssi),
      noise === null ? '' : String(noise),
      snr === null ? '' : String(snr),
      w.ssid,
      w.bssid,
      apName !== undefined ? apName : '',
      known(w.channel),
      known(w.band),
      known(w.channelWidth),
      known(w.txRate),
      w.phyMode,
      w.security,
      mbps(i.tcpDownload),
      mbps(i.tcpUpload),
      mbps(i.udpDownload),
      mbps(i.udpUpload),
      i.udpDownload !== null && i.udpDownload.jitterMs !== null ? String(i.udpDownload.jitterMs) : '',
      i.udpDownload !== null && i.udpDownload.lostPackets !== null ? String(i.udpDownload.lostPackets) : '',
      new Date(p.timestamp).toISOString(),
    ];
    const quoted: string[] = [];
    for (const cell of cells) {
      quoted.push(csvCell(cell));
    }
    rows.push(quoted.join(','));
  }
  return rows.join('\n') + '\n';
}

/**
 * The file name the web app uses for the points export:
 * "<floor plan without extension>-survey-points.csv".
 */
export function csvFileName(floorPlan: string): string {
  const base: string = floorPlan.replace(/\.[^.]+$/, '');
  return `${base === '' ? 'survey' : base}-survey-points.csv`;
}
