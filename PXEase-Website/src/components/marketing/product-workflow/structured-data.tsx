type StructuredDataProps = Readonly<{
  values: readonly unknown[];
}>;

function serializeStructuredData(value: unknown): string {
  return (JSON.stringify(value) ?? "null")
    .replaceAll("<", "\\u003c")
    .replaceAll(">", "\\u003e")
    .replaceAll("&", "\\u0026")
    .replaceAll("\u2028", "\\u2028")
    .replaceAll("\u2029", "\\u2029");
}

export function StructuredData({ values }: StructuredDataProps) {
  return values.map((value, index) => {
    const serializedValue = serializeStructuredData(value);

    return (
      <script
        key={`${index}:${serializedValue}`}
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: serializedValue }}
      />
    );
  });
}
