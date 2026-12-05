import type { Metadata } from "next";
import { Reviews } from "@/features/reviews/Reviews";

export const metadata: Metadata = { title: "Reviews" };

export default function ReviewsPage() {
  return <Reviews />;
}
