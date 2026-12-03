require "taiwan_payments"

keys = {hash_key: "ejCk326UnaZWKisg", hash_iv: "q9jcZX8Ib9LM8wYk"} # ECPay's public e-invoice test merchant

data = TaiwanPayments::ECPay::AesCipher.encrypt({"Name" => "Test", "ID" => "A123456789"}, **keys)
puts data
puts JSON.generate(TaiwanPayments::ECPay::AesCipher.decrypt(data, **keys))
