/**
 * Log.ets - the app's logger, on hilog. Mirrors the web app's tslog setup:
 * a named logger per module, info/debug in debug builds.
 */
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x1290;

export class Logger {
  private readonly tag: string;

  constructor(tag: string) {
    this.tag = `WHM/${tag}`;
  }

  info(message: string): void {
    hilog.info(DOMAIN, this.tag, '%{public}s', message);
  }

  debug(message: string): void {
    hilog.debug(DOMAIN, this.tag, '%{public}s', message);
  }

  warn(message: string): void {
    hilog.warn(DOMAIN, this.tag, '%{public}s', message);
  }

  error(message: string): void {
    hilog.error(DOMAIN, this.tag, '%{public}s', message);
  }
}

const loggers: Map<string, Logger> = new Map<string, Logger>();

export function getLogger(tag: string): Logger {
  const existing: Logger | undefined = loggers.get(tag);
  if (existing !== undefined) {
    return existing;
  }
  const created: Logger = new Logger(tag);
  loggers.set(tag, created);
  return created;
}
