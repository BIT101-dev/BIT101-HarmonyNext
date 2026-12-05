import { AuthFlowError } from '../auth/AuthFailure';
import { FreeClassroomQueryService, classroomDate } from './freeClassroomQueryService';
import { BuildingInfo, FreeClassroomRow, buildClassroomDayRows, validateClassroomTimes } from './freeClassroomRepository';
import { PeriodTime } from './periodTimes';

export interface BuildingClassroomState {
  buildingId: string;
  loading: boolean;
  rows: FreeClassroomRow[];
  errorText: string;
  cacheValidUntilMs: number;
  hasResult: boolean;
  date: string;
  version: number;
}
export interface FreeClassroomPageState {
  loading: boolean;
  error: string;
  buildings: BuildingInfo[];
  expanded: string[];
  rooms: BuildingClassroomState[];
}
export interface FreeClassroomPageDeps {
  queries: FreeClassroomQueryService;
  times(): PeriodTime[];
  version(): number;
  campus?: () => string;
  changed(state: FreeClassroomPageState): void;
  now?: () => number;
}
export function nextClassroomChange(now: number, times: PeriodTime[]): number {
  validateClassroomTimes(times);
  const date = new Date(now);
  let next = new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1).getTime();
  for (const time of times) {
    for (const clock of [time.start, time.end]) {
      const value = new Date(date.getFullYear(), date.getMonth(), date.getDate(),
        Number(clock.slice(0, 2)), Number(clock.slice(3, 5))).getTime();
      if (value > now) next = Math.min(next, value);
    }
  }
  return next;
}
export class FreeClassroomPageModel {
  private state: FreeClassroomPageState = { loading: false, error: '', buildings: [], expanded: [], rooms: [] };
  private generation: number = 0;
  private active: boolean = false;
  private campus: string = '';
  private requests: Map<string, Promise<void>> = new Map();
  private roomGenerations: Map<string, number> = new Map();
  private readonly now: () => number;
  constructor(private deps: FreeClassroomPageDeps) { this.now = () => this.deps.now ? this.deps.now() : Date.now(); }
  private emit(): void { this.deps.changed(JSON.parse(JSON.stringify(this.state)) as FreeClassroomPageState); }
  stop(): void {
    this.active = false; this.generation++; this.requests.clear(); this.roomGenerations.clear();
    this.state = { loading: false, error: '', buildings: [], expanded: [], rooms: [] };
    this.emit();
  }
  invalidateSession(): void {
    this.state.rooms = this.state.rooms.map(state => {
      return { buildingId: state.buildingId, loading: state.loading, rows: [], errorText: state.errorText,
        cacheValidUntilMs: 0, hasResult: false, date: classroomDate(this.now()), version: this.deps.version() };
    });
    this.emit();
  }
  async start(campus: string, force: boolean = false): Promise<void> {
    const sameCampus = this.active && this.campus === campus;
    this.active = true; this.campus = campus; const generation = ++this.generation;
    this.requests.clear(); this.roomGenerations.clear();
    if (!sameCampus) this.state = { loading: false, error: '', buildings: [], expanded: [], rooms: [] };
    this.state.loading = true; this.state.error = '';
    this.state.rooms.forEach(state => { state.loading = false; });
    this.emit();
    const active = (): boolean => this.active && generation === this.generation && campus === this.campus &&
      (!this.deps.campus || this.deps.campus() === campus);
    try {
      const result = await this.deps.queries.getBuildings(campus, active, force);
      await this.deps.queries.publish(result, active, buildings => {
        this.state.buildings = buildings;
        this.state.expanded = this.state.expanded.filter(id => buildings.some(building => building.buildingIndex === id));
        this.state.rooms = this.state.rooms.filter(room => buildings.some(building => building.buildingIndex === room.buildingId));
        this.state.loading = false; this.emit();
      });
    } catch (error) {
      if (!active()) return;
      if (!(error instanceof AuthFlowError && error.kind === 'interaction_cancelled')) {
        this.state.error = error instanceof Error ? error.message : '获取教学楼失败，请重试';
      }
      this.state.loading = false; this.emit();
    }
  }
  private stateFor(id: string): BuildingClassroomState {
    return this.state.rooms.find(state => state.buildingId === id) ?? { buildingId: id, loading: false,
      rows: [], errorText: '', cacheValidUntilMs: 0, hasResult: false, date: '', version: this.deps.version() };
  }
  private setRoom(state: BuildingClassroomState): void {
    this.state.rooms = this.state.rooms.filter(row => row.buildingId !== state.buildingId).concat([state]);
    this.emit();
  }
  async toggle(building: BuildingInfo): Promise<void> {
    const id = building.buildingIndex;
    if (this.state.expanded.includes(id)) {
      this.state.expanded = this.state.expanded.filter(value => value !== id);
      this.roomGenerations.set(id, (this.roomGenerations.get(id) ?? 0) + 1);
      this.requests.delete(id);
      const current = this.stateFor(id); current.loading = false; this.setRoom(current);
      return;
    }
    this.state.expanded.push(id); this.emit();
    await this.load(building, this.stateFor(id).errorText.length > 0, false);
  }
  async load(building: BuildingInfo, force: boolean = true, automatic: boolean = false): Promise<void> {
    const id = building.buildingIndex;
    if (!this.active || !this.state.expanded.includes(id)) return;
    if (this.requests.has(id)) return this.requests.get(id);
    const current = this.stateFor(id);
    if (automatic && current.errorText.length > 0) return;
    if (!force && current.hasResult && current.date === classroomDate(this.now()) &&
      current.version === this.deps.version() && current.cacheValidUntilMs > this.now()) return;
    const generation = this.generation; const roomGeneration = this.roomGenerations.get(id) ?? 0;
    const date = classroomDate(this.now());
    let timesKey = '';
    const active = (): boolean => this.active && generation === this.generation &&
      (!this.deps.campus || this.deps.campus() === this.campus) &&
      roomGeneration === (this.roomGenerations.get(id) ?? 0) && this.state.expanded.includes(id) &&
      date === classroomDate(this.now()) && (!timesKey || timesKey === JSON.stringify(this.deps.times()));
    const keepPrevious = (): boolean => current.date === classroomDate(this.now()) && current.version === this.deps.version();
    this.setRoom({ buildingId: id, loading: true, rows: keepPrevious() ? current.rows : [], errorText: '',
      cacheValidUntilMs: current.cacheValidUntilMs, hasResult: keepPrevious() && current.hasResult,
      date, version: this.deps.version() });
    const operation = Promise.resolve().then(async () => {
      try {
        const times = this.deps.times(); validateClassroomTimes(times); timesKey = JSON.stringify(times);
        const result = await this.deps.queries.getRooms(id, times.length, active, force);
        await this.deps.queries.publish(result, active, rooms => {
          const rows = buildClassroomDayRows(rooms, times.length);
          this.setRoom({ buildingId: id, loading: false, rows, errorText: '',
            cacheValidUntilMs: nextClassroomChange(this.now(), times), hasResult: true,
            date: result.date, version: result.version });
        });
      } catch (error) {
        if (!this.active || generation !== this.generation || roomGeneration !== (this.roomGenerations.get(id) ?? 0)) return;
        const cancelled = error instanceof AuthFlowError && error.kind === 'interaction_cancelled';
        this.setRoom({ buildingId: id, loading: false, rows: keepPrevious() ? current.rows : [],
          errorText: cancelled ? '' : (error instanceof Error ? error.message : '获取教室失败，请重试'),
          cacheValidUntilMs: 0, hasResult: keepPrevious() && current.hasResult,
          date: keepPrevious() ? current.date : '', version: this.deps.version() });
      }
    });
    this.requests.set(id, operation);
    try { await operation; } finally { if (this.requests.get(id) === operation) this.requests.delete(id); }
  }
  async tick(): Promise<void> {
    if (!this.active) return;
    const date = classroomDate(this.now());
    for (const state of this.state.rooms) {
      if (state.date !== date || state.version !== this.deps.version()) {
        state.rows = []; state.hasResult = false; state.cacheValidUntilMs = 0;
      }
    }
    this.emit();
    const jobs: Promise<void>[] = [];
    for (const id of this.state.expanded) {
      const building = this.state.buildings.find(value => value.buildingIndex === id);
      if (building) jobs.push(this.load(building, false, true));
    }
    await Promise.all(jobs);
  }
}
