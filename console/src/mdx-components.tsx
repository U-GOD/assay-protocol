import type { MDXComponents } from "mdx/types";
import Link from "next/link";
import { Callout } from "@/components/Callout";
import { CodeBlock } from "@/components/CodeBlock";
import { HallmarkMark } from "@/components/HallmarkMark";
import { slugify, textOf } from "@/components/slug";
import { Source } from "@/components/Source";

function heading(Tag: "h2" | "h3") {
  return function Heading({ children }: { children?: React.ReactNode }) {
    const id = slugify(textOf(children));
    return (
      <Tag id={id}>
        <a href={`#${id}`} className="heading-anchor">
          {children}
        </a>
      </Tag>
    );
  };
}

// Styling for these elements lives in src/app/docs/article.module.css, applied to the article wrapper.
const components: MDXComponents = {
  h2: heading("h2"),
  h3: heading("h3"),
  pre: (props) => <CodeBlock {...props} />,
  // Reference tables hold long identifiers that must not break mid-word. On narrow screens the table scrolls inside
  // its own region, which is focusable so keyboard users can scroll it, instead of widening the page.
  table: (props) => (
    <div className="table-scroll" role="group" aria-label="Table, scrolls horizontally on narrow screens" tabIndex={0}>
      <table {...props} />
    </div>
  ),
  a: ({ href = "", children }) =>
    href.startsWith("/") || href.startsWith("#") ? <Link href={href}>{children}</Link> : <a href={href}>{children}</a>,
  Callout,
  HallmarkMark,
  Source,
};

export function useMDXComponents(): MDXComponents {
  return components;
}
