import type { IsoDateTime } from "../shared";

export interface Clock {
  now(): IsoDateTime;
}
