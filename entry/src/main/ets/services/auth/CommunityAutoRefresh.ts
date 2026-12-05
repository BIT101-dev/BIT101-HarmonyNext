export interface CommunityAutoRefreshDeps {
  online(): Promise<boolean>;
  refresh(isActive: () => boolean): Promise<void>;
}

/** Lifecycle revisions prevent an old connectivity check from starting work. */
export class CommunityAutoRefresh {
  private foreground: boolean = false;
  private revision: number = 0;
  private timer: number = -1;
  private busy: boolean = false;
  constructor(private deps: CommunityAutoRefreshDeps) {}

  setForeground(value: boolean): void {
    if (this.foreground === value) return;
    this.foreground = value;
    this.revision++;
    if (this.timer !== -1) clearInterval(this.timer);
    this.timer = -1;
    if (value) {
      this.tick().catch(() => {});
      this.timer = setInterval(() => { this.tick().catch(() => {}); }, 30000);
    }
  }

  async tick(): Promise<void> {
    if (!this.foreground || this.busy) return;
    const revision = this.revision;
    const active = (): boolean => this.foreground && revision === this.revision;
    this.busy = true;
    try {
      if (await this.deps.online() && active()) await this.deps.refresh(active);
    } finally { this.busy = false; }
  }
}
