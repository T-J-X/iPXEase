import { IPXEaseMark } from "@/components/brand/IPXEaseMark";
import { TopologyTrace } from "@/components/brand/TopologyTrace";

import styles from "./home.module.css";

export function HomeBootSignalAperture() {
  return (
    <span className={styles.bootAperture}>
      <span className={styles.bootApertureMark}>
        <IPXEaseMark />
      </span>
      <TopologyTrace className={styles.bootApertureTrace} />
    </span>
  );
}
