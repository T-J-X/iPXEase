// @vitest-environment jsdom

import { cleanup, render, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it } from "vitest";

import {
  ResponsiveRecords,
  type ResponsiveRecordColumns,
} from "../ResponsiveRecords";

type RecordRow = { scope: string; status: string };

const columns: ResponsiveRecordColumns<RecordRow> = [
  { cell: (row) => row.scope, header: "Scope", id: "scope" },
  { cell: (row) => row.status, header: "Status", id: "status" },
];

afterEach(cleanup);

describe("ResponsiveRecords", () => {
  it("retains native table relationships for every visual layout", () => {
    render(
      <ResponsiveRecords
        caption="Qualification records"
        columns={columns}
        getRowKey={(row) => row.scope}
        rows={[{ scope: "macOS arm64", status: "Qualified" }]}
      />,
    );

    const table = screen.getByRole("table", { name: "Qualification records" });

    expect(within(table).getAllByRole("columnheader")).toHaveLength(2);
    expect(
      within(table)
        .getByRole("cell", { name: "macOS arm64" })
        .getAttribute("data-label"),
    ).toBe("Scope");
  });

  it("spans the full column count for an empty state", () => {
    render(
      <ResponsiveRecords
        caption="Empty records"
        columns={columns}
        getRowKey={(row) => row.scope}
        rows={[]}
      />,
    );

    expect(
      screen
        .getByRole("cell", { name: "No records are available." })
        .getAttribute("colspan"),
    ).toBe("2");
  });
});
