"use client";

import { useQueryClient } from "@tanstack/react-query";
import { useEffect, useId, useMemo, useReducer, useState } from "react";
import { formatPips, HallmarkMark } from "@/components/HallmarkMark";
import type { Address, HookSummary, NetworkInfo, PoolInfo, ProtocolError, SwapRequest, TxRequest } from "@/protocol/boundary";
import { useProtocolState, useRead } from "../data";
import { AddressText } from "../ui";
import app from "../app.module.css";
import styles from "./swap.module.css";
import { announcements, type Phase, reduce, stepOf } from "./machine";
import { OutcomePanel } from "./OutcomePanel";
import { deadlineFrom, formatToken, inputToken, type Mode, parseAmount, specifiedToken, unspecifiedToken } from "./present";
import type { Wallet } from "./wallet";
import { errorWording } from "./wording";

interface Props {
  network: NetworkInfo;
  hooks: HookSummary[];
  pools: PoolInfo[];
  wallet: Wallet;
  walletLoadFailed: boolean;
}

const isProtocolError = (e: unknown): e is ProtocolError => typeof e === "object" && e !== null && typeof (e as { kind?: unknown }).kind === "string";

const unsupportedWords: Record<NonNullable<PoolInfo["unsupportedReason"]>, string> = {
  "native-currency": "Refused before the swap: native ETH pools are not supported.",
  "static-fee-above-hallmark": "Not measured: the pool's fee is above the hallmark. A swap here would record nothing and is not offered.",
  "hook-not-guardable": "Refused before the swap: the hook is not active, not bonded, or no longer runs its registered code.",
};

export function SwapForm({ network, hooks, pools, wallet, walletLoadFailed }: Props) {
  const ids = useId();
  const state = useProtocolState();
  const queryClient = useQueryClient();
  const protocol = state.status === "ready" ? state.protocol : null;
  const fixture = state.status === "ready" ? state.fixture : undefined;


  // Form values live outside the state machine, so they survive every error.
  const [poolId, setPoolId] = useState(() => {
    const q = new URLSearchParams(window.location.search);
    const asked = q.get("pool");
    const hookAsked = q.get("hook")?.toLowerCase();
    const byHook = hookAsked ? pools.filter((p) => p.hook.toLowerCase() === hookAsked) : [];
    return (pools.find((p) => p.poolId === asked) ?? byHook.find((p) => p.supported) ?? byHook[0] ?? pools.find((p) => p.supported) ?? pools[0]!).poolId;
  });
  const [zeroForOne, setZeroForOne] = useState(true);
  const [mode, setMode] = useState<Mode>("exact-input");
  const [amountText, setAmountText] = useState("");
  const [limitText, setLimitText] = useState("");
  const [minutes, setMinutes] = useState("20");
  const [recipientText, setRecipientText] = useState("");
  const [reporterText, setReporterText] = useState("");
  const [confirmed, setConfirmed] = useState(false);
  const [phase, dispatch] = useReducer(reduce, { name: "editing" } as Phase);
  const [now, setNow] = useState(() => Date.now());

  const pool = pools.find((p) => p.poolId === poolId)!;
  const hook = hooks.find((h) => h.hook.toLowerCase() === pool.hook.toLowerCase());
  const account = wallet.status === "connected" ? wallet.address : undefined;
  const wrongChain = wallet.status === "connected" && wallet.chainId !== network.chainId;
  const step = stepOf(phase, now);
  const busy = step === "simulating" || step === "approving" || step === "signing" || step === "pending";

  // Anything that changes the request invalidates the simulation and the confirmation.
  const edit = <T,>(set: (v: T) => void) => (v: T) => {
    set(v);
    setConfirmed(false);
    dispatch({ type: "edit" });
  };
  useEffect(() => {
    setConfirmed(false);
    dispatch({ type: "edit" });
  }, [account, wallet.chainId]);

  // The staleness rule needs a clock only while a simulation is on screen; one check per ten seconds.
  useEffect(() => {
    if (phase.name !== "simulated") return;
    const t = setInterval(() => setNow(Date.now()), 10_000);
    return () => clearInterval(t);
  }, [phase.name]);

  const specified = specifiedToken(pool, zeroForOne, mode);
  const other = unspecifiedToken(pool, zeroForOne, mode);
  const amount = parseAmount(amountText, specified.decimals);
  const limit = limitText.trim() === "" ? (mode === "exact-input" ? 0n : null) : parseAmount(limitText, other.decimals);
  const recipient = (recipientText.trim() || account) as Address | undefined;
  const reporter = reporterText.trim() as Address | "";
  const validAddress = (a: string) => /^0x[0-9a-fA-F]{40}$/.test(a);

  const problems: string[] = [];
  if (amountText.trim() !== "" && amount === null) problems.push(`Enter the amount as a number with at most ${specified.decimals} decimals.`);
  if (amount === 0n) problems.push("Refused before the swap: the amount is zero.");
  if (limit === null) problems.push(mode === "exact-output" ? `Enter the most ${other.symbol} you will pay. Exact output needs a limit.` : `Enter the limit as a number with at most ${other.decimals} decimals.`);
  if (recipientText.trim() !== "" && !validAddress(recipientText.trim())) problems.push("Refused before the swap: the recipient is not a valid address.");
  if (reporter !== "" && !validAddress(reporter)) problems.push("The reporter is not a valid address.");
  const mins = Number(minutes);
  if (!Number.isInteger(mins) || mins < 1 || mins > 60) problems.push("Choose a deadline from 1 to 60 minutes.");

  const payToken = inputToken(pool, zeroForOne);
  const balance = useRead(["token-state", payToken.address, account ?? "none", phase.name === "done" ? "after" : "before"], (p) =>
    account ? p.getTokenState(payToken.address, account) : Promise.resolve(null),
  );

  const prepared = useMemo(() => (fixture ? fixture.preparedAmounts(poolId, zeroForOne, mode) : []), [fixture, poolId, zeroForOne, mode]);

  const request = (): SwapRequest | null => {
    if (!account || !recipient || amount === null || amount === 0n || limit === null || problems.length > 0) return null;
    return {
      poolId,
      zeroForOne,
      mode,
      amount,
      limit,
      recipient,
      ...(reporter ? { reporter } : {}),
      deadline: deadlineFrom(Date.now(), mins),
      account,
    };
  };

  /** `already`: the phase is already simulating (after an approval, or a stale preview before signing). */
  async function simulate(r: SwapRequest, already = false) {
    if (!protocol) return;
    if (!already) dispatch({ type: "simulate", request: r });
    try {
      const preview = await protocol.previewSwap(r);
      const at = Date.now();
      setNow(at);
      dispatch({ type: "simulated", preview, at });
    } catch (e) {
      dispatch({ type: "simulation-failed", error: isProtocolError(e) ? e : protocol.decodeError(e) });
    }
  }

  const sendTx = (tx: TxRequest) => wallet.send(tx);

  async function approve() {
    if (!protocol || phase.name !== "simulated" || !phase.preview.needsApproval) return;
    const { token, amount: needed } = phase.preview.needsApproval;
    const r = phase.request;
    dispatch({ type: "approve" });
    try {
      const hash = await sendTx(protocol.buildApproval(token, needed));
      dispatch({ type: "approval-sent", hash });
      const receipt = await wallet.waitForReceipt(hash);
      if (receipt.status !== "success") throw new Error("The approval transaction reverted.");
      dispatch({ type: "approved" });
      await simulate(r, true);
    } catch (e) {
      dispatch({ type: "tx-error", error: protocol.decodeError(e) });
    }
  }

  async function execute() {
    if (!protocol || phase.name !== "simulated" || !confirmed) return;
    const { request: r, preview } = phase;
    dispatch({ type: "sign" });
    try {
      // The prediction holds only for the state it was simulated on. If that state changed (a swap moved the pool,
      // the hook's status or the allowance changed), nothing is sent and the swap is simulated again.
      if (!(await protocol.isPreviewCurrent(r, preview))) {
        dispatch({ type: "preview-stale" });
        setConfirmed(false);
        await simulate(r, true);
        return;
      }
      const hash = await sendTx(protocol.buildSwap(r));
      dispatch({ type: "sent", hash });
      const receipt = await wallet.waitForReceipt(hash);
      const outcome = await protocol.decodeSwapReceipt(receipt, r);
      dispatch({ type: "confirmed", outcome, block: receipt.blockNumber });
      // The swap changed protocol state (pool price; after a violation, the hook's status and bond): reads again.
      void queryClient.invalidateQueries();
    } catch (e) {
      dispatch({ type: "tx-error", error: protocol.decodeError(e) });
    }
    setConfirmed(false);
  }

  const shown = phase.name === "simulated" || phase.name === "approving" || phase.name === "signing" || phase.name === "pending" || phase.name === "tx-error" ? phase.preview : null;
  const shownRequest = "request" in phase ? phase.request : null;
  const hallmark = hook?.activeHallmark;
  const extraBps = hallmark ? (zeroForOne ? hallmark.maxExtraBps0to1 : hallmark.maxExtraBps1to0) : undefined;

  return (
    <div className={styles.flow}>
      <p className={styles.live} role="status" aria-live="polite">
        {announcements[step]}
      </p>

      {/* 1. Wallet */}
      <section className={styles.stage} aria-labelledby={`${ids}-wallet`}>
        <h2 id={`${ids}-wallet`}>
          <span className={styles.n}>1</span> Wallet
        </h2>
        {wallet.status !== "connected" ? (
          <>
            <p className={styles.help}>
              Connect a browser wallet to simulate and send. The console never asks for a private key or recovery
              phrase; your wallet signs. This build accepts only {network.name} (chain {network.chainId}).
            </p>
            {wallet.status === "idle" || wallet.status === "loading" ? (
              <div className={styles.actions}>
                <button type="button" className={`${app.button} ${styles.primary}`} disabled={wallet.status === "loading"} onClick={() => wallet.connect()}>
                  {wallet.status === "loading" ? "Looking for browser wallets" : "Connect a browser wallet"}
                </button>
              </div>
            ) : wallet.connectors.length === 0 ? (
              <p className={app.notice} role="alert">
                No browser wallet was found. Install or enable one, then reload this page.
              </p>
            ) : (
              <div className={styles.actions}>
                {wallet.connectors.map((c) => (
                  <button key={c.id} type="button" className={app.button} disabled={wallet.status === "connecting"} onClick={() => wallet.connect(c.id)}>
                    Connect {c.name}
                  </button>
                ))}
              </div>
            )}
            {wallet.status === "connecting" ? <p className={styles.progress}>Waiting for your wallet.</p> : null}
            {walletLoadFailed ? (
              <p className={app.notice} role="alert">
                The wallet code could not be loaded. Check your connection, then try again.
              </p>
            ) : null}
            {wallet.connectError && wallet.status === "disconnected" ? (
              <p className={app.notice} role="alert">
                {protocol?.decodeError(wallet.connectError).kind === "wallet" ? "The connection was rejected in the wallet." : "The wallet did not connect."} Nothing was shared.
              </p>
            ) : null}
          </>
        ) : (
          <>
            <dl className={styles.facts}>
              <dt>Account</dt>
              <dd>
                <AddressText value={wallet.address!} copy />
              </dd>
              <dt>Network</dt>
              <dd className={wrongChain ? styles.warnText : undefined}>
                {wrongChain ? `Chain ${wallet.chainId}, not ${network.name}` : `${network.name} (chain ${network.chainId})`}
              </dd>
              <dt>Wallet</dt>
              <dd>{wallet.connectorName ?? "Browser wallet"}</dd>
            </dl>
            {wrongChain ? (
              <div className={`${app.notice} ${app.warn}`} role="alert">
                <h3>Wrong network</h3>
                <p>
                  Your wallet is on chain {wallet.chainId}. Switch it to {network.name} (chain {network.chainId}) to
                  simulate and send. Nothing is sent on any other network.
                </p>
              </div>
            ) : null}
            <div className={styles.actions}>
              {wrongChain ? (
                <button type="button" className={`${app.button} ${styles.primary}`} disabled={wallet.switching} onClick={() => wallet.switchChain()}>
                  Switch to {network.name}
                </button>
              ) : null}
              <button type="button" className={app.button} disabled={busy} onClick={() => wallet.disconnect()}>
                Disconnect
              </button>
            </div>
          </>
        )}
      </section>

      {/* 2. Pool and amount */}
      <section className={styles.stage} aria-labelledby={`${ids}-trade`}>
        <h2 id={`${ids}-trade`}>
          <span className={styles.n}>2</span> Pool and amount
        </h2>
        <fieldset className={styles.fields} disabled={busy}>
          <legend className="visually-hidden">Trade</legend>
          <div className={`${styles.field} ${styles.wide}`}>
            <label htmlFor={`${ids}-pool`}>Pool</label>
            <select id={`${ids}-pool`} value={poolId} onChange={(e) => edit(setPoolId)(e.target.value as typeof poolId)}>
              {pools.map((p) => {
                const h = hooks.find((x) => x.hook.toLowerCase() === p.hook.toLowerCase());
                return (
                  <option key={p.poolId} value={p.poolId}>
                    {`${h?.name ?? h?.label ?? "Unknown hook"}: ${p.currency0.symbol} / ${p.currency1.symbol}, ${p.fee.dynamic ? "dynamic fee" : formatPips(p.fee.staticPips ?? 0)}${p.supported ? "" : " (cannot be guarded)"}`}
                  </option>
                );
              })}
            </select>
          </div>
          <div className={styles.field}>
            <label htmlFor={`${ids}-dir`}>Direction</label>
            <select id={`${ids}-dir`} value={zeroForOne ? "0" : "1"} onChange={(e) => edit(setZeroForOne)(e.target.value === "0")}>
              <option value="0">
                {pool.currency0.symbol} to {pool.currency1.symbol}
              </option>
              <option value="1">
                {pool.currency1.symbol} to {pool.currency0.symbol}
              </option>
            </select>
          </div>
          <div className={styles.field}>
            <label htmlFor={`${ids}-mode`}>Fix the</label>
            <select id={`${ids}-mode`} value={mode} onChange={(e) => edit(setMode)(e.target.value as Mode)}>
              <option value="exact-input">Amount you pay (exact input)</option>
              <option value="exact-output">Amount you receive (exact output)</option>
            </select>
          </div>
          <div className={`${styles.field} ${styles.amountField}`}>
            <label htmlFor={`${ids}-amount`}>
              {mode === "exact-input" ? "You pay" : "You receive"}, {specified.symbol}
            </label>
            <input
              id={`${ids}-amount`}
              inputMode="decimal"
              autoComplete="off"
              spellCheck={false}
              value={amountText}
              onChange={(e) => edit(setAmountText)(e.target.value)}
              aria-describedby={prepared.length ? `${ids}-prepared` : undefined}
            />
          </div>
          <div className={styles.field}>
            <label htmlFor={`${ids}-limit`}>
              {mode === "exact-input" ? `Least you accept, ${other.symbol}` : `Most you pay, ${other.symbol}`}
            </label>
            <input id={`${ids}-limit`} inputMode="decimal" autoComplete="off" spellCheck={false} value={limitText} onChange={(e) => edit(setLimitText)(e.target.value)} aria-describedby={`${ids}-limit-help`} />
            <span id={`${ids}-limit-help`} className={styles.hint}>
              Your own limit, checked by the router after measurement.{mode === "exact-input" ? " Empty means no minimum." : ""}
            </span>
          </div>
          <div className={styles.field}>
            <label htmlFor={`${ids}-deadline`}>Deadline, minutes</label>
            <input id={`${ids}-deadline`} inputMode="numeric" autoComplete="off" value={minutes} onChange={(e) => edit(setMinutes)(e.target.value)} />
          </div>
          <details className={styles.more}>
            <summary>Recipient and reporter</summary>
            <div className={styles.field}>
              <label htmlFor={`${ids}-recipient`}>Recipient</label>
              <input id={`${ids}-recipient`} autoComplete="off" spellCheck={false} placeholder={account ?? "Your account"} value={recipientText} onChange={(e) => edit(setRecipientText)(e.target.value)} />
            </div>
            <div className={styles.field}>
              <label htmlFor={`${ids}-reporter`}>Reporter, receives a bounty if a violation is recorded</label>
              <input id={`${ids}-reporter`} autoComplete="off" spellCheck={false} placeholder={account ?? "Your account"} value={reporterText} onChange={(e) => edit(setReporterText)(e.target.value)} />
            </div>
          </details>
        </fieldset>
        {account && balance.data ? (
          <p className={styles.hint}>
            Your balance: {formatToken(balance.data.balance, payToken)}
            {fixture ? " (fixture value)" : ""}.
          </p>
        ) : account && balance.isError ? (
          <p className={styles.hint}>Your balance could not be read.</p>
        ) : null}
        {prepared.length ? (
          <p id={`${ids}-prepared`} className={styles.hint}>
            Fixture mode has prepared results for: {prepared.map((a) => formatToken(a, specified)).join(", ")}. Other
            amounts report a failed simulation.
          </p>
        ) : null}
        {problems.length ? (
          <ul className={styles.problems} aria-live="polite">
            {problems.map((p) => (
              <li key={p}>{p}</li>
            ))}
          </ul>
        ) : null}
      </section>

      {/* 3. Hook and hallmark */}
      <section className={styles.stage} aria-labelledby={`${ids}-hook`}>
        <h2 id={`${ids}-hook`}>
          <span className={styles.n}>3</span> Hook and hallmark
        </h2>
        {hook ? (
          <>
            <dl className={styles.facts}>
              <dt>Hook</dt>
              <dd>
                {hook.name ?? hook.label} <AddressText value={hook.hook} />
              </dd>
              <dt>Status</dt>
              <dd>{hook.guardable ? "Active, bonded, registered code" : `${hook.status}, cannot be guarded`}</dd>
              {extraBps !== undefined ? (
                <>
                  <dt>Extra cost allowed, this direction</dt>
                  <dd>{extraBps} bp</dd>
                </>
              ) : null}
            </dl>
            {hallmark ? <HallmarkMark hallmark={hallmark} /> : null}
            {hook.pendingLoosening ? (
              <p className={`${app.notice} ${app.warn}`}>A looser hallmark is queued. Swaps are measured against the active one until it takes effect.</p>
            ) : null}
          </>
        ) : (
          <p className={`${app.notice}`}>The pool's hook is not in the registry's list. It cannot be guarded.</p>
        )}
        {!pool.supported && pool.unsupportedReason ? (
          <div className={`${app.notice} ${app.warn}`} role="alert">
            <p>{unsupportedWords[pool.unsupportedReason]}</p>
          </div>
        ) : null}
      </section>

      {/* 4. Simulate */}
      <section className={styles.stage} aria-labelledby={`${ids}-sim`}>
        <h2 id={`${ids}-sim`}>
          <span className={styles.n}>4</span> Simulation
        </h2>
        <p className={styles.help}>
          A simulation predicts the outcome from the current state. It moves nothing and does not guarantee the result:
          the pool, the hook or your balance can change before the transaction is included.
        </p>
        <div className={styles.actions}>
          <button
            type="button"
            className={`${app.button} ${styles.primary}`}
            disabled={busy || !pool.supported || wrongChain || !account || amount === null}
            onClick={() => {
              const r = request();
              if (r) void simulate(r);
            }}
          >
            Simulate swap
          </button>
          {!account ? <span className={styles.hint}>Connect a wallet first.</span> : null}
        </div>
        {phase.name === "simulating" ? <p className={styles.progress}>Simulating.</p> : null}
        {phase.name === "simulation-failed" ? (
          <div className={`${app.notice}`} role="alert">
            <h3>The simulation could not be completed</h3>
            <p>{"message" in phase.error ? phase.error.message.replace(/\.$/, "") : errorWording(phase.error).title}. Nothing was sent. Your entries are kept.</p>
          </div>
        ) : null}
        {shown && shownRequest ? (
          <OutcomePanel outcome={shown.predicted} predicted baselineAvailable={shown.baselineAvailable} pool={pool} zeroForOne={shownRequest.zeroForOne} mode={shownRequest.mode} fixture={!!fixture} />
        ) : null}
        {step === "stale" ? (
          <p className={`${app.notice} ${app.warn}`} role="alert">
            This simulation is more than a minute old. Simulate again before sending.
          </p>
        ) : null}
        {(phase.name === "simulating" || phase.name === "simulated") && phase.changed ? (
          <p className={`${app.notice} ${app.warn}`} role="alert">
            The chain changed after the last simulation, so nothing was sent. The swap was simulated again on the current
            state. Review the new prediction before sending.
          </p>
        ) : null}
      </section>

      {/* 5. Confirm and send */}
      <section className={styles.stage} aria-labelledby={`${ids}-send`}>
        <h2 id={`${ids}-send`}>
          <span className={styles.n}>5</span> Confirm and send
        </h2>
        {fixture ? (
          <p className={`${app.notice} ${app.warn}`} role="note">
            Fixture mode. Approvals and swaps are sent to local Anvil as zero-value transactions with no data, to the
            fixture addresses. They call no Assay contract. The outcome shown after inclusion is the prepared fixture
            result, not one decoded from protocol events.
          </p>
        ) : null}
        {step === "needs-approval" && phase.name === "simulated" && phase.preview.needsApproval ? (
          <>
            <p className={styles.help}>
              AssayRouter needs an allowance of exactly {formatToken(phase.preview.needsApproval.amount, inputToken(pool, phase.request.zeroForOne))} before it can
              take your input. Approving does not swap.
            </p>
            <button type="button" className={`${app.button} ${styles.primary}`} onClick={() => void approve()}>
              Approve {inputToken(pool, phase.request.zeroForOne).symbol}
            </button>
          </>
        ) : null}
        {step === "approving" ? <p className={styles.progress}>Waiting for the approval. Confirm it in your wallet if asked.</p> : null}
        {step === "ready" && phase.name === "simulated" ? (
          <>
            <dl className={styles.facts}>
              <dt>To</dt>
              <dd>
                AssayRouter <AddressText value={network.contracts.router} />
              </dd>
              <dt>From</dt>
              <dd>{account ? <AddressText value={account} /> : null}</dd>
              <dt>Network</dt>
              <dd>
                {network.name} (chain {network.chainId})
              </dd>
              <dt>{phase.request.mode === "exact-input" ? "Least you accept" : "Most you pay"}</dt>
              <dd>
                {phase.request.limit === 0n ? "No minimum" : formatToken(phase.request.limit, unspecifiedToken(pool, phase.request.zeroForOne, phase.request.mode))}
              </dd>
            </dl>
            <label className={styles.confirm}>
              <input type="checkbox" checked={confirmed} onChange={(e) => setConfirmed(e.target.checked)} />
              <span>
                {phase.preview.predicted.kind === "violation-recorded" || phase.preview.predicted.kind === "violation-not-recorded"
                  ? "I understand this swap is predicted to move no tokens and to record a violation against the hook."
                  : "I understand the simulation is a prediction. The outcome is known only after the transaction is included."}
              </span>
            </label>
            <div className={styles.actions}>
              <button type="button" className={`${app.button} ${styles.primary}`} disabled={!confirmed || wrongChain} onClick={() => void execute()}>
                Execute guarded swap
              </button>
            </div>
          </>
        ) : null}
        {step === "blocked" ? <p className={styles.help}>The simulation predicts a failure, so there is nothing to send. Change the trade and simulate again.</p> : null}
        {step === "edit" || step === "simulating" || step === "simulation-failed" ? <p className={styles.help}>Simulate first. Nothing can be sent without a current simulation.</p> : null}
      </section>

      {/* 6. Status and outcome */}
      <section className={styles.stage} aria-labelledby={`${ids}-status`}>
        <h2 id={`${ids}-status`}>
          <span className={styles.n}>6</span> Status and outcome
        </h2>
        {step === "signing" ? <p className={styles.progress}>Confirm the transaction in your wallet.</p> : null}
        {phase.name === "pending" ? (
          <dl className={styles.facts}>
            <dt>Status</dt>
            <dd>Sent, waiting to be included in a block</dd>
            <dt>Transaction</dt>
            <dd>
              <AddressText value={phase.hash} copy />
            </dd>
          </dl>
        ) : null}
        {phase.name === "tx-error" ? (
          <div className={`${app.notice}`} role="alert">
            <h3>{phase.error.kind === "wallet" ? `${phase.during === "approval" ? "Approval" : "Swap"} rejected in the wallet` : `The ${phase.during === "approval" ? "approval" : "swap"} transaction failed`}</h3>
            <p>{errorWording(phase.error).text} Your entries are kept. Simulate again to retry.</p>
          </div>
        ) : null}
        {phase.name === "done" ? (
          <OutcomePanel outcome={phase.outcome} predicted={false} baselineAvailable pool={pool} zeroForOne={phase.request.zeroForOne} mode={phase.request.mode} tx={{ hash: phase.hash, block: phase.block }} fixture={!!fixture} headingLevel={3} />
        ) : null}
        {step !== "signing" && phase.name !== "pending" && phase.name !== "tx-error" && phase.name !== "done" ? <p className={styles.help}>No transaction sent.</p> : null}
      </section>
    </div>
  );
}

