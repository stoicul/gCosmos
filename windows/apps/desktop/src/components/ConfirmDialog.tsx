import { AlertTriangle } from "lucide-react";
import { create } from "zustand";
import { Modal } from "./Modal";

export interface ConfirmOptions {
  title: string;
  message: string;
  confirmLabel: string;
  danger?: boolean;
}

interface ConfirmState {
  request: (ConfirmOptions & { resolve: (ok: boolean) => void }) | null;
}

export const useConfirmStore = create<ConfirmState>(() => ({ request: null }));

function settle(ok: boolean) {
  const { request } = useConfirmStore.getState();
  useConfirmStore.setState({ request: null });
  request?.resolve(ok);
}

/** Asks before a step that is hard to take back. Resolves to true only when the user confirms. */
export function confirmAction(options: ConfirmOptions): Promise<boolean> {
  settle(false);
  return new Promise((resolve) => {
    useConfirmStore.setState({ request: { ...options, resolve } });
  });
}

export function ConfirmDialog() {
  const request = useConfirmStore((s) => s.request);
  if (!request) return null;
  return (
    <div className="confirm-layer">
      <Modal
        label={request.title}
        role="alertdialog"
        onClose={() => settle(false)}
        style={{ width: "min(430px, 92vw)" }}
      >
        <div className="confirm-body">
          <div className="confirm-title">
            {request.danger && <AlertTriangle size={16} color="var(--accent-rose)" />}
            <strong>{request.title}</strong>
          </div>
          <div className="confirm-message">{request.message}</div>
          <div className="confirm-actions">
            <button className="btn" autoFocus onClick={() => settle(false)}>
              Cancel
            </button>
            <button
              className={`btn ${request.danger ? "btn-danger" : "btn-primary"}`}
              onClick={() => settle(true)}
            >
              {request.confirmLabel}
            </button>
          </div>
        </div>
      </Modal>
    </div>
  );
}
