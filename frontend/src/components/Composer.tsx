import { useState, type FormEvent, type KeyboardEvent } from "react";
import { ArrowUp, Square } from "lucide-react";
import { getRoleLabel } from "../roleLabels";

interface ComposerProps {
  onSend: (question: string) => void;
  onStop?: () => void;
  isSending?: boolean;
  disabled: boolean;
  activeRole: string;
}

export function Composer({
  onSend,
  onStop,
  isSending = false,
  disabled,
  activeRole,
}: ComposerProps) {
  const [value, setValue] = useState("");

  const submit = () => {
    const trimmed = value.trim();
    if (!trimmed || disabled) return;
    onSend(trimmed);
    setValue("");
  };

  const handleSubmit = (e: FormEvent) => {
    e.preventDefault();
    submit();
  };

  const handleKeyDown = (e: KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key === "Enter" && !e.shiftKey) {
      e.preventDefault();
      submit();
    }
  };

  return (
    <div className="relative z-10 shrink-0 border-t border-slate-200/90 bg-white/85 backdrop-blur-md px-5 py-3.5">
      <form
        onSubmit={handleSubmit}
        className="max-w-4xl mx-auto flex items-end gap-2.5 bg-white/95 border border-slate-200 rounded-xl px-3 py-2 shadow-sm focus-within:border-brand-500 focus-within:ring-2 focus-within:ring-brand-100 transition-all"
      >
        <textarea
          rows={1}
          value={value}
          onChange={(e) => setValue(e.target.value)}
          onKeyDown={handleKeyDown}
          disabled={disabled}
          placeholder={`Ask about utilisation, rent, lease clauses, or data freshness as ${getRoleLabel(activeRole)}...`}
          className="flex-1 bg-transparent resize-none text-sm text-slate-800 placeholder:text-slate-400 focus:outline-none py-1.5 max-h-32 leading-relaxed"
        />
        {isSending ? (
          <button
            type="button"
            onClick={onStop}
            className="w-9 h-9 rounded-lg bg-[#9d4f55] hover:bg-[#854046] text-white flex items-center justify-center transition-colors shrink-0 shadow-sm"
            aria-label="Stop running query"
            title="Stop running query"
          >
            <Square className="w-3.5 h-3.5 fill-current" />
          </button>
        ) : (
          <button
            type="submit"
            disabled={disabled || !value.trim()}
            className="w-9 h-9 rounded-lg bg-brand-600 hover:bg-brand-700 disabled:bg-slate-300 text-white flex items-center justify-center transition-colors shrink-0"
            aria-label="Send message"
          >
            <ArrowUp className="w-4 h-4" />
          </button>
        )}
      </form>
      <div className="max-w-4xl mx-auto mt-1.5 flex items-center justify-between text-[11px] text-slate-400 px-1">
        <span>Press Enter to send &middot; Shift + Enter for new line</span>
        <span>Governed by Snowflake Row Access &amp; Masking Policies</span>
      </div>
    </div>
  );
}
