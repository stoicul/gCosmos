/** Folder name `git clone` would pick: the last part of the URL without `.git`. */
export function repoNameFromUrl(url: string): string | null {
  const last = url
    .trim()
    .replace(/[?#].*$/, "")
    .replace(/[\\/]+$/, "")
    .split(/[\\/:]/)
    .pop();
  const name = (last ?? "").replace(/\.git$/i, "").replace(/[<>:"|?*]/g, "");
  return name && name !== "." && name !== ".." ? name : null;
}

export function joinPath(parent: string, name: string): string {
  const sep = parent.includes("/") && !parent.includes("\\") ? "/" : "\\";
  return `${parent.replace(/[\\/]+$/, "")}${sep}${name}`;
}
