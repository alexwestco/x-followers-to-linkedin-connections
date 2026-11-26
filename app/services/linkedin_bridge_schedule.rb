class LinkedinBridgeSchedule
  def self.call(account, now: Time.current, resume: false)
    account.with_lock do
      queue = account.invitations.queued.where(manually_scheduled: false).order(:created_at, :id).to_a
      zone = ActiveSupport::TimeZone[account.timezone]
      day = now.in_time_zone(zone).to_date + (resume ? 0 : 1)
      until queue.empty?
        if !account.weekdays_only? || (1..5).cover?(day.wday)
          midnight = zone.local(day.year, day.month, day.day)
          fixed = account.invitations.where(manually_scheduled: true, status: %w[queued leased sending]).where(scheduled_at: midnight...midnight.advance(days: 1)).count
          pending_fixed = account.invitations.queued.where(manually_scheduled: true).count
          count = [[account.invite_limit(queue.size + pending_fixed) - fixed, 0].max, queue.size].min
          start_hour, start_minute = account.start_time.split(":").map(&:to_i)
          end_hour, end_minute = account.end_time.split(":").map(&:to_i)
          first = zone.local(day.year, day.month, day.day, start_hour, start_minute)
          last = zone.local(day.year, day.month, day.day, end_hour, end_minute)
          if resume && day == now.in_time_zone(zone).to_date
            first = [first, now + 2.minutes].max
            used = account.invitations.where(started_at: zone.local(day.year, day.month, day.day)...zone.local(day.year, day.month, day.day).advance(days: 1)).count
            count = [count, [account.invite_limit(queue.size + pending_fixed + used) - used - fixed, 0].max].min
          end
          if first > last || count.zero?
            day += 1
            next
          end
          queue.shift(count).each_with_index do |invitation, index|
            offset = count == 1 ? 0 : (last - first) * index / (count - 1)
            invitation.update!(scheduled_at: first + offset)
          end
        end
        day += 1
      end
    end
  end
end
