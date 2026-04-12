# frozen_string_literal: true

class SophosKiller < Formula
  desc "Force-kill the Sophos Endpoint scan extension"
  homepage "https://github.com/picone/sophos-killer"
  url "https://github.com/picone/sophos-killer.git",
      branch:   "main",
      revision: "18d2945e0aff4206e8db2d15e52a50d29edb1b61"
  version "0.1.1"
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
    pgrep_log = testpath/"pgrep.log"
    kill = testpath/"kill"
    date = testpath/"date"
    kill_log = testpath/"kill.log"

    pgrep.write <<~SH
      #!/bin/sh
      printf '%s\\n' "\\$*" > "#{pgrep_log}"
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

    assert_equal "-f -x com\\\\.sophos\\\\.endpoint\\\\.scanextension\n", pgrep_log.read
    assert_equal "-9 4242\n", kill_log.read
  end
end
