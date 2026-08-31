import type {
  PersistedSupportRequest,
  SubmitSupportRequestCommand,
  SupportRequestId,
} from "../support";
import type { IsoDateTime } from "../shared";

export interface PersistSupportRequestResult {
  readonly disposition: "created" | "duplicate";
  /** Duplicate submissions return the originally committed request/reference. */
  readonly request: PersistedSupportRequest;
}

export interface SupportRepository {
  create(command: SubmitSupportRequestCommand): Promise<PersistSupportRequestResult>;
  markDeletionPending(id: SupportRequestId, at: IsoDateTime): Promise<void>;
}
