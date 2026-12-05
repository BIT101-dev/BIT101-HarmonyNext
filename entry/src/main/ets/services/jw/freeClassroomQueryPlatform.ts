import { FreeClassroomRepository } from './freeClassroomRepository';
import { FreeClassroomQueryService } from './freeClassroomQueryService';
import { TokenStore } from '../storage/tokenStore';
import { SchoolLoginMode } from '../school/SchoolAuthTypes';
import { detectSchoolLoginMode } from '../school/SchoolNetworkProbe';
import { authenticationSession } from '../auth/AuthenticationSession';

const repositories: Map<SchoolLoginMode, FreeClassroomRepository> = new Map();
function repository(mode: SchoolLoginMode): FreeClassroomRepository {
  let value = repositories.get(mode);
  if (!value) { value = new FreeClassroomRepository({ mode, routeRepository: repository }); repositories.set(mode, value); }
  return value;
}
export const freeClassroomQueries = new FreeClassroomQueryService({
  username: async () => new TokenStore().getUsername(),
  mode: async () => {
    const stored = await new TokenStore().getSchoolLoginMode();
    return stored === 'inner' || stored === 'webvpn' ? stored : await detectSchoolLoginMode();
  },
  campuses: async (mode, active) => repository(mode).getCampusInfosWithSession(active),
  buildings: async (mode, campus, active) => repository(mode).getBuildingInfosWithSession(campus, active),
  rooms: async (mode, building, date, active) => repository(mode).getCurrentDayClassrooms(building, date, active),
});
authenticationSession.observeIdentity(() => { freeClassroomQueries.clear(); repositories.clear(); });
authenticationSession.observeSchoolVersion(() => { freeClassroomQueries.clearCompleted(); });
