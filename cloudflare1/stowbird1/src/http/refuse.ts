export type Refusal = { status: number; code: string; message: string; retryAfter?: number };

/** An answer other than yes. The message is shown to people, so it never holds private details. */
export class Refuse extends Error {
  readonly refusal: Refusal;
  constructor(status: number, code: string, message: string, retryAfter?: number) {
    super(code);
    this.refusal = { status, code, message, ...(retryAfter ? { retryAfter } : {}) };
  }
}
