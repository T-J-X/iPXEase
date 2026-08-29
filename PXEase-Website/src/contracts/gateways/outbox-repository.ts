import type {
  ClaimJobsCommand,
  CompleteJobCommand,
  EnqueueOutboxJobCommand,
  LeasedJob,
  RetryJobCommand,
} from "../jobs";
import type { IsoDateTime, JobId } from "../shared";

export interface OutboxRepository {
  enqueue(command: EnqueueOutboxJobCommand): Promise<JobId>;
  claim(command: ClaimJobsCommand): Promise<readonly LeasedJob[]>;
  heartbeat(
    jobId: JobId,
    workerId: string,
    expectedVersion: bigint,
    leaseExpiresAt: IsoDateTime,
  ): Promise<boolean>;
  complete(command: CompleteJobCommand): Promise<boolean>;
  retry(command: RetryJobCommand): Promise<boolean>;
  moveToManualReview(
    jobId: JobId,
    workerId: string,
    expectedVersion: bigint,
    reasonCode: string,
  ): Promise<boolean>;
}
