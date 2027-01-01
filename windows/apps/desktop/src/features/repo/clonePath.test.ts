import { describe, expect, it } from "vitest";
import { joinPath, repoNameFromUrl } from "./clonePath";

describe("clone destination", () => {
  it("takes the folder name from HTTPS and SSH addresses", () => {
    expect(repoNameFromUrl("https://github.com/owner/repo.git")).toBe("repo");
    expect(repoNameFromUrl("https://github.com/owner/repo/")).toBe("repo");
    expect(repoNameFromUrl("git@github.com:owner/my.tool.git")).toBe("my.tool");
    expect(repoNameFromUrl("")).toBeNull();
  });

  it("joins with the separator the parent already uses", () => {
    expect(joinPath("D:\\development\\", "repo")).toBe("D:\\development\\repo");
    expect(joinPath("/home/me", "repo")).toBe("/home/me/repo");
  });
});
