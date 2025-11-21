import { describe, expect, it } from "vitest";
import { types } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;

describe("Supplier Verification and Rating System", () => {
  it("ensures simnet is initialized", () => {
    expect(simnet.blockHeight).toBeDefined();
  });

  it("should verify contract functions exist", () => {
    const principalArg = types.principal(deployer.address);
    const { result: initResult } = simnet.callReadOnlyFn(
      "supplier-verification",
      "is-admin",
      [principalArg],
      deployer.address
    );
    expect(initResult).toBeDefined();
  });
});
