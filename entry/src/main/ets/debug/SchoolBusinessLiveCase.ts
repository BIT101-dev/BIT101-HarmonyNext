import { LoginCoordinator } from '../services/auth/LoginCoordinator';
import { CourseScheduleApiRepository } from '../services/jw/courseScheduleApiRepository';
import { CourseTermRepository } from '../services/jw/courseTermRepository';
import { ExamScheduleRepository } from '../services/jw/examScheduleRepository';
import { freeClassroomQueries } from '../services/jw/freeClassroomQueryPlatform';
import { sortFreeClassroomRowsForAndroidDisplay } from '../services/jw/freeClassroomRepository';
import { FreeClassroomPageModel, FreeClassroomPageState } from '../services/jw/freeClassroomPageModel';
import { getDefaultPeriodTimes } from '../services/jw/periodTimes';
import { authenticationSession } from '../services/auth/AuthenticationSession';
import { TokenStore } from '../services/storage/tokenStore';
import { DebugCase } from './DebugCase';
import { loadDebugCredentials } from './DebugCredentials';

export class SchoolBusinessLiveCase extends DebugCase {
  readonly name = 'School login, calendar and teaching center';

  async run(): Promise<void> {
    const { TEST_USERNAME, TEST_PASSWORD } = loadDebugCredentials();
    const result = await new LoginCoordinator().login({
      sid: TEST_USERNAME,
      password: TEST_PASSWORD,
      path: 'school',
      connectCommunity: false,
    });
    this.logInfo('mode', result.mode, 'school', result.schoolOk, 'lexue', result.lexueOk,
      'calendar events', result.syncedCalendarCount, 'teaching center', result.teachingCenterOk);
    this.assertTrue(result.schoolOk && !result.bit101Ok, 'Expected independent school login');
    this.assertTrue(await new TokenStore().getUsername() === TEST_USERNAME, 'Unexpected school account');

    const options = { mode: result.mode };
    const term = await new CourseTermRepository(options).getCurrentTerm();
    this.logInfo('current term', term);
    const courses = await new CourseScheduleApiRepository(options).getCourses(term);
    this.logInfo('courses', courses.length);
    const exams = await new ExamScheduleRepository(options).getExams(term);
    this.logInfo('exams', exams.length);
    this.assertTrue(result.lexueOk === true && result.teachingCenterOk === true &&
      result.warnings?.length === 0, 'School login returned a calendar or teaching center warning');
    await this.checkClassrooms(TEST_USERNAME);
  }

  private async checkClassrooms(owner: string): Promise<void> {
    const campuses = await freeClassroomQueries.getCampuses(() => true, true);
    this.assertTrue(campuses.owner === owner && campuses.value.length > 0, 'Expected campuses for the signed-in account');
    let state: FreeClassroomPageState = { loading: false, error: '', buildings: [], expanded: [], rooms: [] };
    const model = new FreeClassroomPageModel({
      queries: freeClassroomQueries,
      times: getDefaultPeriodTimes,
      version: () => authenticationSession.domainVersion('school'),
      changed: next => { state = next; },
    });
    try {
      let sampledBuildings = 0;
      const times = getDefaultPeriodTimes();
      const orderedCampuses = [...campuses.value].sort((a, b) =>
        Number(b.displayName.includes('良乡')) - Number(a.displayName.includes('良乡')));
      for (const campus of orderedCampuses) {
        await model.start(campus.code, true);
        this.assertTrue(!state.error, 'Building query failed: ' + state.error);
        for (const building of state.buildings.slice(0, 3)) {
          await model.toggle(building);
          const room = state.rooms.find(item => item.buildingId === building.buildingIndex);
          if (!room || !room.hasResult) throw new Error(room?.errorText || 'No classroom result was published');
          if (room.rows.length === 0) continue;
          sampledBuildings++;
          this.assertTrue(room.rows.every(row => row.freePeriods.length + row.busyPeriods.length === times.length),
            'Each classroom must account for every period');
          this.logInfo('classrooms', room.date, campuses.mode, campus.displayName, building.buildingName,
            'campuses', campuses.value.length, 'buildings', state.buildings.length, 'rooms', room.rows.length,
            'with booked periods', room.rows.filter(row => row.busyPeriods.length > 0).length);
          for (let i = 0; i < times.length; i++) {
            const expected = room.rows.filter(row => row.busyPeriods.indexOf(i + 1) < 0);
            const visible = sortFreeClassroomRowsForAndroidDisplay(room.rows, times, times[i].start, 5, true);
            const visibleNames = new Set(visible.map(row => row.classroomName));
            this.assertTrue(expected.length === visible.length && expected.every(row => visibleNames.has(row.classroomName)),
              'Hide-busy list differs from occupancy at start of period ' + (i + 1));
            if (visible.length > 0 && visible.length < room.rows.length) {
              this.logInfo('hide busy at', times[i].start, 'period', i + 1, 'visible', visible.length, 'of', room.rows.length);
              return;
            }
          }
          if (sampledBuildings >= 4) {
            this.logInfo('No mixed occupancy in the sampled buildings today');
            return;
          }
        }
      }
      this.assertTrue(sampledBuildings > 0, 'No populated classroom sample in the first three buildings of each campus');
    } finally {
      model.stop();
    }
  }
}
