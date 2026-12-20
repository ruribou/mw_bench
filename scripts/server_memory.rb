# 指定したプロセスとその子孫のメモリ使用量（PSSの合計、MB）を表示する（scripts/bench.shから呼ばれる）。
# PSSは共有メモリをプロセス数で割って数えるので、forkするサーバーでも二重に数えない。Linux専用。
exit unless File.exist?("/proc/self/smaps_rollup")

parents = Dir["/proc/[0-9]*/status"].filter_map do |path|
  [ path[/\d+/].to_i, File.read(path)[/^PPid:\s+(\d+)/, 1].to_i ]
rescue Errno::ENOENT, Errno::ESRCH
  nil
end
children = parents.group_by(&:last).transform_values { |pairs| pairs.map(&:first) }

pids = []
queue = [ Integer(ARGV.fetch(0)) ]
while (pid = queue.shift)
  pids << pid
  queue.concat(children.fetch(pid, []))
end

kilobytes = pids.sum { |pid| File.read("/proc/#{pid}/smaps_rollup")[/^Pss:\s+(\d+)/, 1].to_i }
puts (kilobytes / 1024.0).round(1)
