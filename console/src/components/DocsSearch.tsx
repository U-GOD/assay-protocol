"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useId, useRef, useState } from "react";
import { searchDocs, type SearchEntry, type SearchResult } from "@/docs/search";
import styles from "./DocsSearch.module.css";

/**
 * Documentation search. The index (built from the MDX sources) is fetched on first focus, so pages that are only
 * read never download it. Results are ordinary links; the result count is announced politely.
 */
export function DocsSearch() {
  const id = useId();
  const [index, setIndex] = useState<SearchEntry[] | null>(null);
  const [failed, setFailed] = useState(false);
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<SearchResult[]>([]);
  const loading = useRef(false);
  const root = useRef<HTMLDivElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const path = usePathname();
  const shownPath = useRef(path);

  // Text typed before hydration is in the field but not in state: adopt it.
  useEffect(() => {
    if (input.current?.value) setQuery(input.current.value);
  }, []);
  // Clear the query after navigating to another page (not on first render).
  useEffect(() => {
    if (shownPath.current !== path) setQuery("");
    shownPath.current = path;
  }, [path]);
  useEffect(() => {
    if (query.trim().length > 1) load();
    setResults(index ? searchDocs(index, query) : []);
  }, [index, query]);

  function load() {
    if (index || failed || loading.current) return;
    loading.current = true;
    fetch("/docs/search-index.json")
      .then((r) => (r.ok ? r.json() : Promise.reject(new Error(String(r.status)))))
      .then((data: SearchEntry[]) => setIndex(data))
      .catch(() => setFailed(true))
      .finally(() => {
        loading.current = false;
      });
  }

  const open = query.trim().length > 1;
  const status = failed
    ? "Search is unavailable."
    : !open
      ? ""
      : index === null
        ? "Loading the search index."
        : results.length === 0
          ? "No results."
          : `${results.length} result${results.length === 1 ? "" : "s"}.`;

  return (
    <div className={styles.search} ref={root} role="search">
      <label htmlFor={`${id}-q`} className="visually-hidden">
        Search the documentation
      </label>
      <input
        ref={input}
        id={`${id}-q`}
        type="search"
        className={styles.input}
        placeholder="Search the documentation"
        autoComplete="off"
        value={query}
        onFocus={load}
        onChange={(e) => setQuery(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Escape") setQuery("");
        }}
        aria-describedby={`${id}-s`}
      />
      <p id={`${id}-s`} className="visually-hidden" role="status">
        {status}
      </p>
      {open ? (
        <div className={styles.panel}>
          {results.length > 0 ? (
            <ul className={styles.results}>
              {results.map((r, i) => (
                <li key={`${i}-${r.href}`}>
                  <Link href={r.href} onClick={() => setQuery("")}>
                    <span className={styles.page}>{r.page}</span>
                    {r.heading ? <span className={styles.heading}>{r.heading}</span> : null}
                    <span className={styles.excerpt}>{r.excerpt}</span>
                  </Link>
                </li>
              ))}
            </ul>
          ) : (
            <p className={styles.empty} aria-hidden="true">
              {status}
            </p>
          )}
        </div>
      ) : null}
    </div>
  );
}
