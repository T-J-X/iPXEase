import styles from "./trust-support-legal.module.css";

export interface SectionIndexItem {
  readonly id: string;
  readonly label: string;
}

export interface SectionIndexProps {
  readonly items: readonly SectionIndexItem[];
  readonly label?: string;
}

export function SectionIndex({ items, label = "On this page" }: SectionIndexProps) {
  return (
    <nav aria-label={label} className={styles.contents}>
      <h2 className={styles.contentsTitle}>{label}</h2>
      <ul className={styles.contentsList}>
        {items.map((item) => (
          <li key={item.id}>
            <a href={`#${item.id}`}>{item.label}</a>
          </li>
        ))}
      </ul>
    </nav>
  );
}
