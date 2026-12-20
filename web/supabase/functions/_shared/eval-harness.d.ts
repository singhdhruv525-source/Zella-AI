// Types for eval-harness.js (the Zella Voice evaluation harness), for Deno importers.
export type Json = Record<string, unknown>;
export type Db = { rpc(fn: string, args: Json): Promise<unknown> };
export type RuleCheck = { key: string; test(assistant: unknown, businessId: string): boolean };
export type CheckResult = { key: string; passed: boolean };
export type EvalCase = { id: string; question: string; expect_contains: string[]; expect_none: boolean };
export type CaseResult = { case_id: string; passed: boolean; status: string };
export declare const RULE_CHECKS: RuleCheck[];
export declare function ruleChecks(assistant: unknown, businessId: string): CheckResult[];
export declare function fakeToolCall(question: string, businessId: string, n: number): Json;
export declare function runCase(db: Db, assistant: unknown, businessId: string, c: EvalCase, n: number): Promise<CaseResult>;
export declare function runBusinessEval(db: Db, businessId: string): Promise<unknown>;
