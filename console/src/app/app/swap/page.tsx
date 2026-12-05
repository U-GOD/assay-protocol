import type { Metadata } from "next";
import { Swap } from "@/features/swap/Swap";

export const metadata: Metadata = { title: "Guarded swap" };

export default function SwapPage() {
  return <Swap />;
}
