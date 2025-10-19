import { describe, expect, it } from "vitest";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const alice = accounts.get("wallet_1")!;
const bob = accounts.get("wallet_2")!;

describe("Supplier Verification and Rating System", () => {
  it("ensures simnet is initialized", () => {
    expect(simnet.blockHeight).toBeDefined();
  });

  it("should verify contract functions exist", () => {
    // Just verify the functions can be called without errors
    const { result: initResult } = simnet.callReadOnlyFn(
      "supplier-verification",
      "is-admin",
      [simnet.getAccounts().get("deployer")!],
      simnet.getAccounts().get("deployer")!
    );
    // Should not throw an error - just checking the function exists
    expect(initResult).toBeDefined();
  });
});
