import type { Key, ReactNode } from "react";

import styles from "./data.module.css";

export type ResponsiveRecordColumn<Row> = {
  cell: (row: Row) => ReactNode;
  header: string;
  id: string;
};

export type ResponsiveRecordColumns<Row> = readonly [
  ResponsiveRecordColumn<Row>,
  ...ResponsiveRecordColumn<Row>[],
];

export type ResponsiveRecordsProps<Row> = {
  caption: string;
  captionMode?: "visible" | "visually-hidden";
  columns: ResponsiveRecordColumns<Row>;
  emptyState?: ReactNode;
  getRowKey: (row: Row) => Key;
  rows: readonly Row[];
};

export function ResponsiveRecords<Row>({
  caption,
  captionMode = "visible",
  columns,
  emptyState = "No records are available.",
  getRowKey,
  rows,
}: ResponsiveRecordsProps<Row>) {
  return (
    <div className={styles.tableWrap}>
      <table className={styles.table}>
        <caption className={styles.caption} data-mode={captionMode}>
          {caption}
        </caption>
        <thead>
          <tr>
            {columns.map((column) => (
              <th key={column.id} scope="col">
                {column.header}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.length === 0 ? (
            <tr>
              <td className={styles.emptyCell} colSpan={columns.length}>
                {emptyState}
              </td>
            </tr>
          ) : (
            rows.map((row) => (
              <tr className={styles.recordRow} key={getRowKey(row)}>
                {columns.map((column) => (
                  <td data-label={column.header} key={column.id}>
                    <span aria-hidden="true" className={styles.cellLabel}>
                      {column.header}
                    </span>
                    <div className={styles.cellValue}>{column.cell(row)}</div>
                  </td>
                ))}
              </tr>
            ))
          )}
        </tbody>
      </table>
    </div>
  );
}
