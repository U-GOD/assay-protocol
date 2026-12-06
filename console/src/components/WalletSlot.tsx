"use client";

import { type ComponentType, useEffect, useState } from "react";

/** Loads the wallet control after the page has rendered, so it is not part of any page's initial JavaScript. */
export function WalletSlot() {
  const [Button, setButton] = useState<ComponentType | null>(null);
  useEffect(() => {
    import("./WalletButton").then((m) => setButton(() => m.WalletButton)).catch(() => {});
  }, []);
  return Button ? <Button /> : null;
}
