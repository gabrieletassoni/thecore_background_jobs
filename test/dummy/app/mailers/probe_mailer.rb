class ProbeMailer < ApplicationMailer
  # Fails while building the mail, as an SMTP refusal fails while delivering it.
  def failing_email(path, secret)
    File.open(path, "a") { |f| f.puts("mail #{secret.size}") }
    raise Net::SMTPFatalError, "552 message size exceeds limit"
  end
end
