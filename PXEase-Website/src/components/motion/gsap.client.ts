"use client";

import { useGSAP } from "@gsap/react";
import { gsap } from "gsap";

// This module is only reachable through BootSignalLoader's literal dynamic
// import. Module evaluation is the single registration point for the app load.
gsap.registerPlugin(useGSAP);

export { gsap, useGSAP };
