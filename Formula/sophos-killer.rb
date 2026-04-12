# frozen_string_literal: true

class SophosKiller < Formula
  desc "Force-kill the Sophos Endpoint scan extension"
  homepage "https://github.com/picone/sophos-killer"
  url "https://github.com/picone/sophos-killer.git",
      branch:   "main",
      revision: "c378b94d1cce1678eaa37b82212d883bfac64297"
  version "0.1.0"
  license "MIT"

  def install
    bin.install "bin/sophos-killer"
  end

  service do
    run opt_bin/"sophos-killer"
    keep_alive true
    require_root true
    environment_variables PATH: std_service_path_env
    log_path var/"log/sophos-killer.log"
    error_log_path var/"log/sophos-killer.err.log"
  end

  test do
    pgrep = testpath/"pgrep"
    kill = testpath/"kill"
    date = testpath/"date"
    kill_log = testpath/"kill.log"

    pgrep.write <<~SH
      #!/bin/sh
      printf '4242\\n'
    SH

    kill.write <<~SH
      #!/bin/sh
      printf '%s\\n' "\\$*" >> "#{kill_log}"
    SH

    date.write <<~SH
      #!/bin/sh
      printf '2026-04-10T00:00:00+0800\\n'
    SH

    chmod 0755, [pgrep, kill, date]

    with_env(
      "SOPHOS_KILLER_RUN_ONCE" => "1",
      "SOPHOS_KILLER_PGREP"    => pgrep.to_s,
      "SOPHOS_KILLER_KILL"     => kill.to_s,
      "SOPHOS_KILLER_DATE"     => date.to_s,
    ) do
      system bin/"sophos-killer"
    end

    assert_equal "-9 4242\n", kill_log.read
  end
end
