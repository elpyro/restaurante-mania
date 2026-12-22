import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { listDocuments } from "@/lib/firebase/rest";

describe("listDocuments", () => {
  const originalApiKey = process.env.NEXT_PUBLIC_FIREBASE_API_KEY;
  const originalProjectId = process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID;
  const originalServiceAccount = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;

  beforeEach(() => {
    process.env.NEXT_PUBLIC_FIREBASE_API_KEY = "test-api-key";
    process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID = "test-project";
    delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    if (originalApiKey === undefined) {
      delete process.env.NEXT_PUBLIC_FIREBASE_API_KEY;
    } else {
      process.env.NEXT_PUBLIC_FIREBASE_API_KEY = originalApiKey;
    }
    if (originalProjectId === undefined) {
      delete process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID;
    } else {
      process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID = originalProjectId;
    }
    if (originalServiceAccount === undefined) {
      delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
    } else {
      process.env.FIREBASE_SERVICE_ACCOUNT_JSON = originalServiceAccount;
    }
  });

  it("recorre todas las páginas usando nextPageToken", async () => {
    const base =
      "projects/test-project/databases/(default)/documents/tenants/verde/customers";
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(
        new Response(
          JSON.stringify({
            documents: [
              { name: `${base}/c1`, fields: { id: { stringValue: "c1" } } },
            ],
            nextPageToken: "page-2",
          }),
          { status: 200 },
        ),
      )
      .mockResolvedValueOnce(
        new Response(
          JSON.stringify({
            documents: [
              { name: `${base}/c2`, fields: { id: { stringValue: "c2" } } },
            ],
          }),
          { status: 200 },
        ),
      );
    vi.stubGlobal("fetch", fetchMock);

    const ids = await listDocuments(
      "tenants/verde/customers",
      (doc) => doc.data.id as string,
    );

    expect(ids).toEqual(["c1", "c2"]);
    expect(fetchMock).toHaveBeenCalledTimes(2);
    const firstUrl = String(fetchMock.mock.calls[0]?.[0]);
    const secondUrl = String(fetchMock.mock.calls[1]?.[0]);
    expect(firstUrl).toContain("pageSize=200");
    expect(firstUrl).not.toContain("pageToken=");
    expect(secondUrl).toContain("pageToken=page-2");
  });
});
