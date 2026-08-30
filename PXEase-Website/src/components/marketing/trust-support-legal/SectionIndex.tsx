import { Container } from "@/components/ui/Container";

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
    <div className={styles.contentsBand}>
      <Container>
        <nav aria-label={label} className={styles.contents}>
          <p className={styles.contentsTitle}>{label}</p>
          <ul className={styles.contentsList}>
            {items.map((item) => (
              <li key={item.id}>
                <a href={`#${item.id}`}>{item.label}</a>
              </li>
            ))}
          </ul>
        </nav>
      </Container>
    </div>
  );
}
